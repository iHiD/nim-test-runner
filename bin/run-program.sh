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
        printf '@launched\ttests.results_per_test\tprograms.stdout\tprograms.structured_errors\tprograms.stdout_per_line\tprograms.executed_lines\n' >&9
    else
        printf '@launched\ttests.results_per_test\tprograms.stdout\tprograms.structured_errors\tprograms.stdout_per_line\n' >&9
    fi
fi

runner_dir=$(cd "$(dirname "$0")/.." && pwd)

cd "$1" || exit 1

if [ ! -x program ]; then
    echo "No built program in $1. Run bin/build-program.sh first." >&2
    exit 1
fi

# The program's error output goes through a file, so an exception that nothing caught can be read from it.
# Only the end of a long error output is kept. When the caller stops the program with TERM,
# this script and the tail outlive it, so what the program wrote still reaches the error output.
error_output=$(mktemp)
exit_code_file=$(mktemp)
trap true TERM
{
    { ./program; echo $? > "${exit_code_file}"; } 2>&1 1>&3 3>&- |
        (trap '' TERM; exec tail -c 1048576 > "${error_output}")
} 3>&1
exit_code=$(cat "${exit_code_file}")
cat "${error_output}" >&2

if [ -n "${exit_code}" ] && [ "${exit_code}" -ne 0 ] && [ -n "${INTEROP_CALLS:-}" ]; then
    # The traceback names each file by its full path, which the caller doesn't need,
    # and names the traced program's own code by the generated .trace/main.nim.
    sed -e "s|$(pwd -P)/||g" -e "s|^\.trace/main\.nim(|main.nim(|" "${error_output}" | awk -v mode=runtime -f "${runner_dir}/bin/program_errors.awk" >&9
fi
rm "${error_output}" "${exit_code_file}"
exit "${exit_code:-143}"
