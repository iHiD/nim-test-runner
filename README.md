# Nim Test Runner for Exercism 
A test runner for Exercism v3 to programatically test a user's solution and report status for in-browser coding.

## Run a program

A caller that runs one program several times builds it once, so building and running are two scripts.

`./bin/build-program.sh <program-dir>` builds `main.nim` in that folder with `nim c --cc:tcc`, along with the modules it imports, and leaves the program in the folder as `program`, traced as described below.
Its output, error output and exit code are the compiler's, so a program that doesn't compile gives an exit code other than 0.

`./bin/run-program.sh <program-dir>` runs that program once.
The caller sets `INTEROP_CALLS` and `INTEROP_REPLIES` to the paths of two named pipes before it starts the script.
The program inherits them, and its library uses them to send each call to the caller and read the reply.
The program's output, error output and exit code are its own.

`bin/build-program.sh` and `bin/run-program.sh` each send one line on the calls pipe, which names the runner's features: `@launched`, then `tests.results_per_test`, `programs.stdout` and `programs.executed_lines`, separated by tabs.
If the traced build didn't compile, the line leaves out `programs.executed_lines`.

### Lines (`programs.executed_lines`)

`bin/build-program.sh` first builds a traced copy of the program.
It writes `.trace/main.nim`, which calls the `traceFile` macro in [program/worlds_trace.nim](program/worlds_trace.nim).
At compile time the macro reads the student's `main.nim`, parses it with its own file name and line numbers, and adds calls to the tracer.
So compile errors and tracebacks still name the student's lines.
A traceback still calls the module's own code `main`, and may name its file `.trace/main.nim`.
If the traced copy doesn't compile, the build removes `.trace` and builds `main.nim` as it is, so any compile error describes the student's code and the program runs untraced.

The traced program writes its events to file descriptor 9, which `bin/run-program.sh` opens on the calls pipe, so they arrive in order with the world calls.

- `@line_started` comes before each statement in `main.nim`, in procs, lambdas and iterators as well as at the top level.
  A line is sent once when two statements in a row are on it.
- A `for` or `while` line is sent again each time the loop goes round, and a `for` line sends its loop variables.
- `@variable_changed` follows each `var` or `let`, each assignment (`x = 1`, `x += 1`, `a[i] = 1`, which reports `a`), and each call statement that changed a variable passed to it, such as `inc x`, `x.add(1)` or `swap(a, b)`.
- A proc's parameters are sent on the proc's own line when it is called.
- Values are Nim's `$`, with strings and characters quoted, cut at 100 bytes.
  A value with no `$` is sent as `?`, and procs are not sent.
- After 10,000 lines the program sends `@lines_stopped` and carries on untraced.

The macro leaves the student's templates, macros, types and constants as they are, and code that runs while compiling sends nothing.
It adds no statement to a block passed to a template, such as unittest's `check:`, because the template may read the block as a list of expressions.
A block that gives a value gets nothing after its last expression, so the value is kept, and a change made by that last line is not sent.
Only `main.nim` is traced.

`./bin/run-tests-in-docker.sh` also runs `bin/run-program-tests.sh`, which builds and runs the programs in `program-tests/` with a stand-in for the caller.
