import maze
import std/sequtils

proc greet(name: string): string =
  "Hello, " & name

proc report() =
  echo "in a proc"

echo "steps: ", 2, " ", @[1, 2]
move()
echo greet("Nim")
report()
echo()
echo "a\ttab"
echo toSeq(1..3).mapIt(it * 2)
stdout.write "written\n"
