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
features='tests.results_per_test\tprograms.stdout'
mkdir -p .trace
printf 'import worlds_trace\ntraceFile("%s/main.nim")\n' "${folder}" > .trace/main.nim
traced_output=$(mktemp)
if nim c --cc:tcc --threads:off --skipUserCfg:on --verbosity:0 --hints:off \
    --path:"${folder}" --path:"${runner_dir}/program" \
    --nimcache:nimcache-traced --out:"${folder}/program" .trace/main.nim > "${traced_output}" 2>&1; then
    features="${features}\tprograms.executed_lines"
    compiled=true
else
    rm -r .trace
    compiled=false
fi

if [ -n "${INTEROP_CALLS:-}" ]; then
    printf '@launched\t%b\n' "${features}" > "${INTEROP_CALLS}"
fi

if [ "${compiled}" = true ]; then
    cat "${traced_output}" >&2
    rm "${traced_output}"
    exit 0
fi
rm "${traced_output}"

exec nim c --cc:tcc --threads:off --skipUserCfg:on --verbosity:0 --hints:off \
    --nimcache:nimcache --out:program main.nim
