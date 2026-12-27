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
    printf '@launched\ttests.results_per_test\tprograms.stdout\tprograms.structured_errors\n' > "${INTEROP_CALLS}"
fi

runner_dir=$(cd "$(dirname "$0")/.." && pwd)

cd "$1" || exit 1

compiler_output=$(mktemp)
nim c --cc:tcc --threads:off --skipUserCfg:on --verbosity:0 --hints:off \
    --nimcache:nimcache --out:program main.nim 2> "${compiler_output}"
exit_code=$?
cat "${compiler_output}" >&2

if [ "${exit_code}" -ne 0 ] && [ -n "${INTEROP_CALLS:-}" ]; then
    # Nim names each file by its full path, which the caller doesn't need.
    sed "s|$(pwd -P)/||g" "${compiler_output}" |
        awk -v mode=compile -f "${runner_dir}/bin/program_errors.awk" > "${INTEROP_CALLS}"
fi
rm "${compiler_output}"
exit "${exit_code}"
