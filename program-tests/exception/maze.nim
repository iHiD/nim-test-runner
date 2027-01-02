import interop

# Each function is a template, so that instantiationInfo() gives the line of the code that calls it.

template move*() =
  discard execInterop("move", instantiationInfo().line)

template turnLeft*() =
  discard execInterop("turn_left", instantiationInfo().line)

template canMove*(): bool =
  execInterop("can_move", instantiationInfo().line) == "true"
