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

`bin/build-program.sh` and `bin/run-program.sh` each send one line on the calls pipe, which names the runner's features: `@launched`, then `tests.results_per_test`, `programs.stdout`, `programs.structured_errors`, `programs.stdout_per_line` and `programs.executed_lines`, separated by tabs.
If the traced build didn't compile, the line leaves out `programs.executed_lines`.

### Errors (`programs.structured_errors`)

When the program doesn't compile, `bin/build-program.sh` sends an `@error_raised` event for the error.
When the program stops with an exception that nothing caught, or with a signal, `bin/run-program.sh` sends one.
The event's fields are the kind, the line, the type and the message, then pairs of a name and a value.
Each field is escaped, so a tab is written `\t`, a new line `\n` and a backslash `\\`.

| Field | Compile error | Runtime error |
|---|---|---|
| kind | `compile` | `runtime` |
| line | The line Nim names | The innermost line of `main.nim` in the traceback, or empty |
| type | Empty | The exception's type, such as `IndexDefect`, or the signal, such as `SIGSEGV` |
| message | Nim's message | The exception's message, or Nim's description of the signal |
| `file` | The file Nim names | `main.nim`, when the line is known |
| `start_column` | The column Nim names, counted from 1 | Not sent |
| `raw` | The text Nim printed for this error, which still goes to the error output | The traceback and the error, as Nim printed them |

After a runtime error, the script sends an `@error_frame_added` event for each place in `main.nim` in the traceback, innermost first.
Its fields are the line, the file and the function, which is `main` for the module's own code.

```
@error_raised	compile	2		undeclared identifier: 'jump'	file	main.nim	start_column	3	raw	main.nim(2, 3) Error: undeclared identifier: 'jump'\n...
```

```
@error_raised	runtime	4	IndexDefect	index 3 not in 0 .. 1	file	main.nim	raw	main.nim(10) main\n...
@error_frame_added	4	main.nim	first
@error_frame_added	7	main.nim	count
@error_frame_added	10	main.nim	main
```

Nim prints its errors as text only, so [bin/program_errors.awk](bin/program_errors.awk) reads the text.
Nim stops at the first compile error, so the build sends one.
Paths in `raw` leave out the folder the program is in.
A program that the caller stops, or that its library stops after a failed call, sends no error.
### Lines (`programs.executed_lines`)

`bin/build-program.sh` first builds a traced copy of the program.
It writes `.trace/main.nim`, which calls the `traceFile` macro in [program/worlds_trace.nim](program/worlds_trace.nim).
At compile time the macro reads the student's `main.nim`, parses it with its own file name and line numbers, and adds calls to the tracer.
So compile errors and tracebacks still name the student's lines, and the module's own code is still called `main` in a traceback.
If the traced copy doesn't compile, the build removes `.trace` and builds `main.nim` as it is, so any compile error describes the student's code and the program runs untraced.

The traced program writes its events to file descriptor 9, which `bin/run-program.sh` opens on the calls pipe, so they arrive in order with the world calls.

- `@line_started` comes before each statement in `main.nim`, in procs, lambdas and iterators as well as at the top level. A line is sent once when two statements in a row are on it.
- A `for` or `while` line is sent again each time the loop goes round, and a `for` line sends its loop variables.
- `@variable_changed` follows each `var` or `let`, each assignment (`x = 1`, `x += 1`, `a[i] = 1`, which reports `a`), and each call statement that changed a variable passed to it, such as `inc x`, `x.add(1)` or `swap(a, b)`.
- A proc's parameters are sent on the proc's own line when it is called.
- Values are Nim's `$`, with strings and characters quoted, cut at 100 bytes. A value with no `$` is sent as `?`. Procs are not sent.
- After 10,000 lines the program sends `@lines_stopped` and carries on untraced.

The macro leaves the student's templates, macros, types and constants as they are, and code that runs while compiling sends nothing.
A block that gives a value gets nothing after its last expression, so the value is kept, and a change made by that last line is not sent.
Only `main.nim` is traced.

### Prints (`programs.stdout_per_line`)

`bin/build-program.sh` compiles every module with `--import:worlds_stdout`, which adds [program/worlds_stdout.nim](program/worlds_stdout.nim).
Its `echo` template replaces `system.echo`, because imported names take priority over `system`'s, and `instantiationInfo()` gives it the line that called it.
For each `echo` in `main.nim`, the program sends `@stdout_written` with that line and the text, escaped, on file descriptor 9, which `bin/run-program.sh` opens on the calls pipe.
The text still goes to stdout as well, and the caller cuts out the text the events cover.

```
@stdout_written	10	steps: 2 @[1, 2]\n
```

An `echo` in a proc sends the line of the `echo`.
Prints in other files, and writes that bypass `echo` (such as `stdout.write`), reach stdout with no event.

`./bin/run-tests-in-docker.sh` also runs `bin/run-program-tests.sh`, which builds and runs the programs in `program-tests/` with a stand-in for the caller.
