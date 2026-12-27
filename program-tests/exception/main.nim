import maze

proc first(steps: seq[int]): int =
  steps[3]

proc count(steps: seq[int]): int =
  first(steps) + 1

move()
echo count(@[1, 2])
