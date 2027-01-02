# Nim Test Runner for Exercism 
A test runner for Exercism v3 to programatically test a user's solution and report status for in-browser coding.

## Run a program

A caller that runs one program several times builds it once, so building and running are two scripts.

`./bin/build-program.sh <program-dir>` builds `main.nim` in that folder with `nim c --cc:tcc`, along with the modules it imports, and leaves the program in the folder as `program`.
Its output, error output and exit code are the compiler's, so a program that doesn't compile gives an exit code other than 0.

`./bin/run-program.sh <program-dir>` runs that program once.
The caller sets `INTEROP_CALLS` and `INTEROP_REPLIES` to the paths of two named pipes before it starts the script.
The program inherits them, and its library uses them to send each call to the caller and read the reply.
The program's output, error output and exit code are its own.

`bin/build-program.sh` and `bin/run-program.sh` each start by sending one line on the calls pipe, which names the runner's features: `@launched`, then `tests.results_per_test`, `programs.stdout` and `programs.structured_errors`, separated by tabs.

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

`./bin/run-tests-in-docker.sh` also runs `bin/run-program-tests.sh`, which builds and runs the programs in `program-tests/` with a stand-in for the caller.
