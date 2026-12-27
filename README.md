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

`bin/build-program.sh` and `bin/run-program.sh` each start by sending one line on the calls pipe, which names the runner's features: `@launched`, then `tests.results_per_test` and `programs.stdout`, separated by tabs.

`./bin/run-tests-in-docker.sh` also runs `bin/run-program-tests.sh`, which builds and runs the programs in `program-tests/` with a stand-in for the caller.
