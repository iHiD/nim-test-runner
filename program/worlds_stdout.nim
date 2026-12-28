## Sends each `echo` in main.nim to the caller, with the line that called it.
##
## The build imports this module into every module with `--import`. Imported
## names take priority over `system`'s, so this `echo` template replaces
## `system.echo`, and `instantiationInfo()` gives it the caller's line.
##
## The event goes to file descriptor 9, which bin/run-program.sh opens on the
## calls pipe, so it arrives in order with the world calls. The text also goes
## to stdout as before, and the caller cuts out the text the events cover.

# Modules that never call `echo` still import this one, without a warning.
{.used.}

import std/[posix, strutils]

var pipe = -2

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

proc worldsEcho*(file: string, line: int, text: string) {.raises: [], gcsafe.} =
  when nimvm:
    system.echo text
  else:
    {.cast(noSideEffect), cast(gcsafe).}:
      # Prints in other files reach stdout with no event, so the caller shows them with no line.
      if file == "main.nim":
        send "@stdout_written\t" & $line & "\t" & escape(text & "\n")
      try:
        system.echo text
      except IOError:
        discard

template echo*(args: varargs[string, `$`]) =
  block:
    var worldsText = ""
    for worldsArg in args:
      worldsText.add worldsArg
    const worldsCaller = instantiationInfo(fullPaths = false)
    worldsEcho(worldsCaller.filename, worldsCaller.line, worldsText)
