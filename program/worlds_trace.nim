## Traces the student's main.nim while it runs.
##
## The build compiles a generated main.nim holding
## `traceFile("<path of the student's main.nim>")`. The macro reads the
## student's file at compile time and returns its code with a call to the
## tracer before each statement and after each change to a variable. The
## parsed code keeps the student's file name and line numbers, so compile
## errors and stack traces still name the student's lines.
##
## The tracer writes its events to file descriptor 9, which bin/run-program.sh
## opens on the calls pipe, so they arrive in order with the world calls.

import std/[macros, posix, strutils]

const
  lineLimit = 10_000
  valueLimit = 100

var
  pipe = -2
  linesStarted = 0
  stopped = false
  lastLine = 0

proc escape(text: string): string =
  text.multiReplace(("\\", "\\\\"), ("\t", "\\t"), ("\n", "\\n"), ("\r", "\\r"))

proc send(event: string) {.raises: [], gcsafe.} =
  {.cast(noSideEffect), cast(gcsafe).}:
    if pipe == -2:
      pipe = if fcntl(9, F_GETFD) != -1: 9 else: -1
    if pipe < 0:
      return
    let text = event & "\n"
    var written = 0
    while written < text.len:
      let n = write(pipe.cint, text[written].unsafeAddr, text.len - written)
      if n < 0 and errno == EINTR:
        continue
      if n <= 0:
        pipe = -1
        return
      written += n

proc worldsLine*(line: int) {.raises: [], gcsafe.} =
  when nimvm:
    discard
  else:
    {.cast(noSideEffect), cast(gcsafe).}:
      if stopped:
        return
      inc linesStarted
      if linesStarted > lineLimit:
        stopped = true
        send "@lines_stopped\t" & $line
        return
      # A loop on one line, or a loop's first time round, starts its line twice in a row.
      if line != lastLine:
        lastLine = line
        send "@line_started\t" & $line

# Cuts a long value at 100 bytes, without splitting a UTF-8 character.
proc shorten(text: string): string =
  if text.len <= valueLimit:
    return text
  var cut = valueLimit
  while cut > 0 and (text[cut].ord and 0xC0) == 0x80:
    dec cut
  text[0 ..< cut]

proc worldsFormat*[T](value: T): string {.raises: [], gcsafe.}

# Formats a seq or an array as `$` does, stopping once it has 100 bytes, so a
# large collection costs no more to send than a small one.
proc formatItems[T](items: openArray[T], opening: string): string {.raises: [], gcsafe.} =
  result = opening
  for i, item in items:
    if i > 0:
      result.add ", "
    if result.len > valueLimit:
      result.add "..."
      return
    result.add worldsFormat(item)
  result.add "]"

proc worldsFormat*[T](value: T): string {.raises: [], gcsafe.} =
  {.cast(noSideEffect), cast(gcsafe).}:
    try:
      when T is string:
        result.addQuoted(if value.len > valueLimit: value[0 ..< valueLimit] else: value)
      elif T is char | cstring:
        result.addQuoted(value)
      elif T is seq:
        result = formatItems(value, "@[")
      elif T is array:
        result = formatItems(value, "[")
      elif compiles($value):
        result = $value
      else:
        result = "?"
    except CatchableError:
      result = "?"
    result = shorten(result)

proc isStopped(): bool {.raises: [], gcsafe.} =
  {.cast(noSideEffect), cast(gcsafe).}:
    result = stopped

proc sendChange(line: int, name, value: string) {.raises: [], gcsafe.} =
  send "@variable_changed\t" & $line & "\t" & escape(name) & "\t" & escape(value)

proc worldsVar*[T](line: int, name: string, value: T) {.raises: [], gcsafe.} =
  when nimvm:
    discard
  else:
    when T isnot (proc):
      if not isStopped():
        sendChange(line, name, worldsFormat(value))

# A statement such as `inc x` or `x.add(1)` changes `x` through a call, so the
# tracer formats `x` before the statement and reports it after if it changed.
proc worldsSnapshot*[T](value: T): string {.raises: [], gcsafe.} =
  when nimvm:
    discard
  else:
    when T isnot (proc):
      if not isStopped():
        result = worldsFormat(value)

proc worldsChanged*[T](line: int, name: string, value: T, before: string) {.raises: [], gcsafe.} =
  when nimvm:
    discard
  else:
    when T isnot (proc):
      if not isStopped():
        let now = worldsFormat(value)
        if now != before:
          sendChange(line, name, now)

# ---- The instrumenter, which runs at compile time ----

const
  routineKinds = {nnkProcDef, nnkFuncDef, nnkMethodDef, nnkIteratorDef, nnkConverterDef,
                  nnkLambda, nnkDo}
  # Statements that declare things and run no code of their own.
  declarationKinds = {nnkImportStmt, nnkImportExceptStmt, nnkFromStmt, nnkIncludeStmt,
                      nnkExportStmt, nnkExportExceptStmt, nnkTypeSection, nnkConstSection,
                      nnkTemplateDef, nnkMacroDef, nnkPragma, nnkCommentStmt, nnkStaticStmt,
                      nnkWhenStmt, nnkMixinStmt, nnkBindStmt, nnkUsingStmt, nnkEmpty} + routineKinds
  # Code the instrumenter leaves as it is: the student's own templates and
  # macros, and code that runs while compiling.
  untouchedKinds = {nnkTemplateDef, nnkMacroDef, nnkTypeSection, nnkConstSection,
                    nnkStaticStmt, nnkImportStmt, nnkImportExceptStmt, nnkFromStmt,
                    nnkIncludeStmt, nnkExportStmt, nnkExportExceptStmt, nnkAsmStmt,
                    nnkPragma, nnkCommentStmt, nnkMixinStmt, nnkBindStmt, nnkUsingStmt}
  branchKinds = {nnkElifBranch, nnkElifExpr, nnkElse, nnkElseExpr, nnkOfBranch,
                 nnkExceptBranch, nnkFinally}
  # Statements that never give a value, even as the last statement of a block that does.
  voidKinds = {nnkAsgn, nnkVarSection, nnkLetSection, nnkForStmt, nnkWhileStmt,
               nnkReturnStmt, nnkDiscardStmt, nnkBreakStmt, nnkContinueStmt, nnkRaiseStmt,
               nnkYieldStmt, nnkDefer}
  # Calls that read their arguments and change none of them.
  readingCalls = ["echo", "debugEcho", "assert", "doAssert", "write", "writeLine", "print"]

proc instrumentList(list: NimNode, givesValue: bool): NimNode
proc instrumentExpr(n: NimNode): NimNode
proc instrumentStatement(st: NimNode, givesValue: bool): NimNode

proc call(fn, at: NimNode, args: varargs[NimNode]): NimNode =
  result = newCall(fn, args)
  result.copyLineInfo(at)

# Wraps an inserted call in `when compiles(...)`, so a name that isn't a
# variable (a module, a type, a proc) is skipped without a compile error.
proc ifCompiles(code: NimNode, check: NimNode = nil): NimNode =
  let check = if check == nil: code else: check
  result = nnkWhenStmt.newTree(
    nnkElifBranch.newTree(newCall(ident"compiles", check.copyNimTree), newStmtList(code)))
  result.copyLineInfo(code)

proc report(line: int, at, name: NimNode): NimNode =
  ifCompiles(call(bindSym"worldsVar", at, newLit(line), newLit($name), ident($name)))

proc isAssignOperator(op: NimNode): bool =
  op.kind == nnkIdent and ($op).endsWith("=") and $op notin ["==", "<=", ">=", "!="]

# The variable at the root of an assignment's target: `a` in `a[i].x = 1`.
proc rootName(target: NimNode): NimNode =
  var n = target
  while n.kind in {nnkBracketExpr, nnkDotExpr, nnkHiddenDeref, nnkDerefExpr, nnkPar} and n.len > 0:
    n = n[0]
  if n.kind == nnkIdent: n else: nil

proc declaredNames(n: NimNode, names: var seq[NimNode]) =
  case n.kind
  of nnkIdent: names.add n
  of nnkPostfix: declaredNames(n[1], names)
  of nnkPragmaExpr: declaredNames(n[0], names)
  of nnkIdentDefs, nnkVarTuple:
    for i in 0 ..< n.len - 2: declaredNames(n[i], names)
  else: discard

# The variables a statement sets, which the tracer reports after it.
proc assignedNames(st: NimNode): seq[NimNode] =
  case st.kind
  of nnkVarSection, nnkLetSection:
    for d in st: declaredNames(d, result)
  of nnkAsgn:
    let name = rootName(st[0])
    if name != nil: result.add name
  of nnkInfix:
    if isAssignOperator(st[0]):
      let name = rootName(st[1])
      if name != nil: result.add name
  else: discard

# The variables a call statement might change: `x` in `inc x`, `x.add(1)` and `add(x, 1)`.
proc passedNames(st: NimNode): seq[NimNode] =
  if st.kind notin {nnkCall, nnkCommand} or st.len == 0:
    return
  var callee = st[0]
  if callee.kind == nnkDotExpr:
    let receiver = rootName(callee[0])
    if receiver != nil and not callee[1].eqIdent("write") and not callee[1].eqIdent("writeLine"):
      result.add receiver
    callee = callee[1]
  if callee.kind == nnkIdent and $callee in readingCalls:
    return
  for arg in st[1 .. ^1]:
    if arg.kind == nnkIdent and arg notin result:
      result.add arg

proc asList(n: NimNode): NimNode =
  if n.kind in {nnkStmtList, nnkStmtListExpr}: n else: newStmtList(n)

proc instrumentRoutine(n: NimNode): NimNode =
  result = n.copyNimTree
  let body = n.body
  if body.kind == nnkEmpty:
    return
  let returns = n.params[0]
  let givesValue = n.kind != nnkIteratorDef and returns.kind != nnkEmpty and
                   not returns.eqIdent("void")
  var list = instrumentList(asList(body), givesValue)
  # Each parameter is reported on the routine's own line, before its first line runs.
  let line = n.lineInfoObj.line
  var params = newStmtList()
  for defs in n.params[1 .. ^1]:
    var names: seq[NimNode]
    declaredNames(defs, names)
    for name in names: params.add report(line, n, name)
  if params.len > 0:
    list = newNimNode(list.kind, list).add(params).add(list[0 .. ^1])
  result.body = list

proc instrumentBranch(branch: NimNode, givesValue: bool): NimNode =
  result = newNimNode(branch.kind, branch)
  for i, child in branch:
    if i == branch.len - 1:
      result.add instrumentList(asList(child), givesValue and branch.kind != nnkFinally)
    else:
      result.add instrumentExpr(child)

# A compound statement such as `if`, `case`, `block`, `try`, `for` or `while`.
proc instrumentCompound(n: NimNode, givesValue: bool): NimNode =
  let bodiesGiveValue = givesValue and n.kind notin {nnkForStmt, nnkWhileStmt}
  result = newNimNode(n.kind, n)
  for i, child in n:
    if child.kind in branchKinds:
      result.add instrumentBranch(child, bodiesGiveValue)
    elif child.kind == nnkStmtList:
      var list = instrumentList(child, bodiesGiveValue)
      let line = n.lineInfoObj.line
      if n.kind in {nnkForStmt, nnkWhileStmt}:
        # Each time round, the loop's own line starts again, with the loop's variables.
        var start = newStmtList(call(bindSym"worldsLine", n, newLit(line)))
        if n.kind == nnkForStmt:
          var names: seq[NimNode]
          for loopVar in n[0 ..< n.len - 2]:
            if loopVar.kind == nnkVarTuple:
              for name in loopVar: (if name.kind == nnkIdent: names.add name)
            elif loopVar.kind == nnkIdent:
              names.add loopVar
          for name in names: start.add report(line, n, name)
        list = newNimNode(list.kind, list).add(start[0 .. ^1]).add(list[0 .. ^1])
      result.add list
    else:
      result.add instrumentExpr(child)

const compoundKinds = {nnkIfStmt, nnkIfExpr, nnkCaseStmt, nnkBlockStmt, nnkBlockExpr,
                       nnkTryStmt, nnkForStmt, nnkWhileStmt, nnkPragmaBlock, nnkDefer}

proc instrumentExpr(n: NimNode): NimNode =
  case n.kind
  of untouchedKinds: n.copyNimTree
  of routineKinds: instrumentRoutine(n)
  of compoundKinds: instrumentCompound(n, true)
  of nnkStmtList, nnkStmtListExpr: instrumentList(n, true)
  of nnkWhenStmt:
    var copy = newNimNode(n.kind, n)
    for branch in n: copy.add instrumentBranch(branch, true)
    copy
  of nnkCharLit .. nnkUInt64Lit, nnkFloatLit .. nnkFloat64Lit, nnkStrLit .. nnkTripleStrLit,
     nnkIdent, nnkSym, nnkEmpty, nnkNilLit:
    n.copyNimTree
  of nnkCall, nnkCommand:
    # A block passed to a template, such as unittest's `check:`, may be read as
    # a list of expressions, so no statement is added to it.
    var copy = newNimNode(n.kind, n)
    for child in n:
      if child.kind == nnkStmtList:
        var list = newNimNode(child.kind, child)
        for st in child: list.add instrumentExpr(st)
        copy.add list
      else:
        copy.add instrumentExpr(child)
    copy
  else:
    var copy = newNimNode(n.kind, n)
    for child in n: copy.add instrumentExpr(child)
    copy

proc instrumentStatement(st: NimNode, givesValue: bool): NimNode =
  case st.kind
  of untouchedKinds: st.copyNimTree
  of routineKinds: instrumentRoutine(st)
  of compoundKinds: instrumentCompound(st, givesValue)
  of nnkWhenStmt:
    var copy = newNimNode(st.kind, st)
    for branch in st: copy.add instrumentBranch(branch, givesValue)
    copy
  else: instrumentExpr(st)

proc instrumentList(list: NimNode, givesValue: bool): NimNode =
  result = newNimNode(list.kind, list)
  for i, st in list:
    let last = i == list.len - 1
    let valueHere = last and givesValue and st.kind notin voidKinds and
                    not (st.kind == nnkInfix and isAssignOperator(st[0]))
    if st.kind in declarationKinds:
      result.add instrumentStatement(st, false)
      continue
    let line = st.lineInfoObj.line
    result.add call(bindSym"worldsLine", st, newLit(line))
    if valueHere:
      result.add instrumentStatement(st, true)
      continue
    var snapshots: seq[(NimNode, NimNode)]
    for name in passedNames(st):
      let before = genSym(nskLet, "before")
      let snapshot = call(bindSym"worldsSnapshot", st, ident($name))
      result.add ifCompiles(newLetStmt(before, snapshot), snapshot)
      snapshots.add (name, before)
    result.add instrumentStatement(st, false)
    for name in assignedNames(st):
      result.add report(line, st, name)
    for (name, before) in snapshots:
      result.add ifCompiles(call(bindSym"worldsChanged", st, newLit(line), newLit($name), ident($name), before))

macro traceFile*(path: static string): untyped =
  result = instrumentList(parseStmt(staticRead(path), path), false)
  when defined(worldsShowTrace):
    echo result.repr
