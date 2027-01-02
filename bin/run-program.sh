#!/usr/bin/env sh

# Synopsis:
# Run the program that bin/build-program.sh built in a folder, once.

# Arguments:
# $1: path to the folder that holds the built program

# Environment:
# INTEROP_CALLS: path to the named pipe the program writes its calls to
# INTEROP_REPLIES: path to the named pipe the program reads the replies from
# A traced program also writes its line events to the calls pipe, on file descriptor 9.

# Output:
# The program's output, error output and exit code.

# Example:
# ./bin/run-program.sh path/to/program/folder/

if [ -z "$1" ]; then
    echo "usage: ./bin/run-program.sh path/to/program/folder/" >&2
    exit 1
fi

# The program inherits this open end of the calls pipe, so a caller that reads
# the pipe until it closes also reads the program's calls.
if [ -n "${INTEROP_CALLS:-}" ]; then
    exec 9> "${INTEROP_CALLS}"
    # bin/build-program.sh leaves .trace in the folder when the traced build compiled.
    if [ -d "$1/.trace" ]; then
        printf '@launched\ttests.results_per_test\tprograms.stdout\tprograms.executed_lines\n' >&9
    else
        printf '@launched\ttests.results_per_test\tprograms.stdout\n' >&9
    fi
fi

cd "$1" || exit 1

if [ ! -x program ]; then
    echo "No built program in $1. Run bin/build-program.sh first." >&2
    exit 1
fi

exec ./program
