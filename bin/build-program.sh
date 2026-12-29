#!/usr/bin/env sh

# Synopsis:
# Build the program in a folder once, so bin/run-program.sh can run it any number of times.

# Arguments:
# $1: path to the folder that holds the program, with main.nim as its entry file

# Output:
# The compiler's output, error output and exit code.
# The built program is left in the folder as `program`, traced if the traced build compiles.

# Example:
# ./bin/build-program.sh path/to/program/folder/

if [ -z "$1" ]; then
    echo "usage: ./bin/build-program.sh path/to/program/folder/" >&2
    exit 1
fi

runner_dir=$(cd "$(dirname "$0")/.." && pwd)

cd "$1" || exit 1
folder=$(pwd -P)

# The traced build compiles a generated .trace/main.nim, whose macro reads the
# student's main.nim and adds a call to the tracer before each statement.
# If it doesn't compile, the build compiles main.nim as it is, so any error
# describes the student's own code, and the program runs untraced.
features='tests.results_per_test\tprograms.stdout\tprograms.structured_errors\tprograms.stdout_per_line'
mkdir -p .trace
printf 'import worlds_trace\ntraceFile("%s/main.nim")\n' "${folder}" > .trace/main.nim
compiler_output=$(mktemp)
if nim c --cc:tcc --threads:off --skipUserCfg:on --verbosity:0 --hints:off \
    --path:"${folder}" --path:"${runner_dir}/program" --import:worlds_stdout \
    --nimcache:nimcache-traced --out:"${folder}/program" .trace/main.nim > "${compiler_output}" 2>&1; then
    features="${features}\tprograms.executed_lines"
    exit_code=0
else
    rm -r .trace
    # Every module imports program/worlds_stdout.nim, whose `echo` sends each print in main.nim with its line.
    nim c --cc:tcc --threads:off --skipUserCfg:on --verbosity:0 --hints:off \
        --path:"${runner_dir}/program" --import:worlds_stdout \
        --nimcache:nimcache --out:program main.nim > "${compiler_output}" 2>&1
    exit_code=$?
fi
cat "${compiler_output}" >&2

if [ -n "${INTEROP_CALLS:-}" ]; then
    printf '@launched\t%b\n' "${features}" > "${INTEROP_CALLS}"
    if [ "${exit_code}" -ne 0 ]; then
        # Nim names each file by its full path, which the caller doesn't need.
        sed "s|${folder}/||g" "${compiler_output}" |
            awk -v mode=compile -f "${runner_dir}/bin/program_errors.awk" > "${INTEROP_CALLS}"
    fi
fi
rm "${compiler_output}"
exit "${exit_code}"
