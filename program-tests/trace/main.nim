import maze

proc walk(steps: int): int =
  var taken = 0
  for i in 1 .. steps:
    move()
    taken += 1
  taken

func double(x: int): int = x * 2
const doubled = double(2)

var total = walk(2)
var path = @["start"]
path.add "end"
inc total
let size = if total > 2: "long" else: "short"
echo size, " ", doubled
