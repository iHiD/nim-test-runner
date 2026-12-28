import std/[os, posix, strutils]

var calls, replies: File

# A student's exit proc or `finally` can't keep the program alive after exitnow.
proc stop(code: cint) {.noreturn.} =
  flushFile(stdout)
  flushFile(stderr)
  exitnow(code)

proc execInterop*(name: string, line: int, args: varargs[string]): string =
  ## Sends a call with the line of the student's code that made it, and returns the reply's value.
  var call = name & "\t" & $line
  for arg in args:
    call.add "\t" & arg

  var reply: string
  try:
    calls.writeLine(call)
    calls.flushFile()
    if not replies.readLine(reply):
      stop(1)
  except IOError:
    stop(1)

  let parts = reply.split('\t', maxsplit = 1)
  case parts[0]
  of "ok": result = if parts.len > 1: parts[1] else: ""
  of "done": stop(0)
  else: stop(1)

if not (existsEnv("INTEROP_CALLS") and existsEnv("INTEROP_REPLIES") and
    calls.open(getEnv("INTEROP_CALLS"), fmWrite) and
    replies.open(getEnv("INTEROP_REPLIES"), fmRead)):
  stderr.writeLine "INTEROP_CALLS and INTEROP_REPLIES must name the two pipes."
  exitnow(1)
discard execInterop("program_started", 0)
