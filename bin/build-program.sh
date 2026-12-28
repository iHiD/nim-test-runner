#!/usr/bin/env sh

# Synopsis:
# Build the program in a folder once, so bin/run-program.sh can run it any number of times.

# Arguments:
# $1: path to the folder that holds the program, with main.nim as its entry file

# Output:
# The compiler's output, error output and exit code.
# The built program is left in the folder as `program`.

# Example:
# ./bin/build-program.sh path/to/program/folder/

if [ -z "$1" ]; then
    echo "usage: ./bin/build-program.sh path/to/program/folder/" >&2
    exit 1
fi

if [ -n "${INTEROP_CALLS:-}" ]; then
    printf '@launched\ttests.results_per_test\tprograms.stdout\tprograms.stdout_per_line\n' > "${INTEROP_CALLS}"
fi

runner_dir=$(cd "$(dirname "$0")/.." && pwd)

cd "$1" || exit 1

# Every module imports program/worlds_stdout.nim, whose `echo` sends each print in main.nim with its line.
exec nim c --cc:tcc --threads:off --skipUserCfg:on --verbosity:0 --hints:off \
    --path:"${runner_dir}/program" --import:worlds_stdout \
    --nimcache:nimcache --out:program main.nim
