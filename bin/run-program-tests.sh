#!/usr/bin/env sh

# Synopsis:
# Test bin/build-program.sh and bin/run-program.sh by building the programs in
# program-tests/ and running them with a stand-in for the caller on the other
# end of the two named pipes.

# Output:
# Outputs what differs from the expected calls, output and exit codes.

# Example:
# ./bin/run-program-tests.sh

exit_code=0
work_dir=$(mktemp -d)

# Copies a program's folder to a place the build can write to, and builds it.
# Every event the build sends is recorded in build-events.
# $1: program folder
build_program() {
    rm -rf "${work_dir}/program"
    cp -r "$1" "${work_dir}/program"
    if [ -p "${work_dir}/build-calls" ]; then rm "${work_dir}/build-calls"; fi
    mkfifo "${work_dir}/build-calls"
    cat "${work_dir}/build-calls" > "${work_dir}/build-events" &
    reader=$!
    # The build opens the pipe more than once, so this end stays open until it has finished, as the caller's does.
    exec 7> "${work_dir}/build-calls"
    INTEROP_CALLS="${work_dir}/build-calls" bin/build-program.sh "${work_dir}/program" > "${work_dir}/build-output" 2>&1
    build_exit_code=$?
    exec 7>&-
    wait "${reader}"
}

# Runs the built program, records each line it sends, and answers each one with the given reply.
# $1: reply to each call
run_program() {
    rm -f "${work_dir}/calls" "${work_dir}/replies"
    mkfifo "${work_dir}/calls" "${work_dir}/replies"
    : > "${work_dir}/received"

    INTEROP_CALLS="${work_dir}/calls" INTEROP_REPLIES="${work_dir}/replies" \
        bin/run-program.sh "${work_dir}/program" > "${work_dir}/output" 2>&1 &
    program=$!

    # A program that never opens the pipes would leave these opens waiting, so they run in the background.
    (
        exec 3< "${work_dir}/calls" 4> "${work_dir}/replies"
        while IFS= read -r call <&3; do
            echo "${call}" >> "${work_dir}/received"
            case "${call}" in @*) continue ;; esac
            case "${call}" in
                program_started*) printf 'ok\n' >&4 ;;
                *) printf '%b\n' "$1" >&4 ;;
            esac
        done
    ) &
    caller=$!

    wait "${program}"
    program_exit_code=$?
    kill "${caller}" 2> /dev/null
    wait "${caller}" 2> /dev/null
}

check() {
    if [ "$2" != "$3" ]; then
        echo "$1: expected '$3', got '$2'"
        exit_code=1
    fi
}

echo "maze: one build, then three runs of it"
build_program program-tests/maze
check "maze: build exit code" "${build_exit_code}" 0
check "maze: build output" "$(cat "${work_dir}/build-output")" ""
# The runs below would fail if they built the program again.
rm "${work_dir}/program/main.nim"

echo "maze: comparing the calls to expected_calls.txt"
run_program 'ok\ttrue'
diff "${work_dir}/received" program-tests/maze/expected_calls.txt || exit_code=1
check "maze: exit code" "${program_exit_code}" 0
check "maze: output" "$(cat "${work_dir}/output")" "Finished"

echo "maze: a failed call stops the program"
run_program 'error\tYou walked into a wall'
check "maze, failed call: calls" "$(tr '\n\t' ', ' < "${work_dir}/received")" "@launched tests.results_per_test programs.stdout programs.structured_errors programs.stdout_per_line programs.executed_lines,program_started 0,@line_started 3,move 3,"
check "maze, failed call: exit code" "${program_exit_code}" 1

echo "maze: a done reply ends the program"
run_program 'done'
check "maze, done: calls" "$(tr '\n\t' ', ' < "${work_dir}/received")" "@launched tests.results_per_test programs.stdout programs.structured_errors programs.stdout_per_line programs.executed_lines,program_started 0,@line_started 3,move 3,"
check "maze, done: exit code" "${program_exit_code}" 0

echo "does-not-compile: the compiler's error and exit code come back from the build"
build_program program-tests/does-not-compile
check "does-not-compile: build exit code" "${build_exit_code}" 1
grep -q "main.nim(1, 18) Error" "${work_dir}/build-output" || {
    echo "does-not-compile: the build's output has no compile error for line 1"
    cat "${work_dir}/build-output"
    exit_code=1
}

echo "does-not-compile: a program that wasn't built doesn't run"
run_program 'ok'
check "does-not-compile: exit code" "${program_exit_code}" 1
grep -q "Run bin/build-program.sh first" "${work_dir}/output" || {
    echo "does-not-compile: the output doesn't say that the program wasn't built"
    exit_code=1
}

echo "compile-error: the build sends an event for the error"
build_program program-tests/compile-error
check "compile-error: build exit code" "${build_exit_code}" 1
diff "${work_dir}/build-events" program-tests/compile-error/expected_events.txt || exit_code=1

echo "exception: the run sends the error and the places in main.nim that were running"
build_program program-tests/exception
check "exception: build exit code" "${build_exit_code}" 0
run_program 'ok'
check "exception: exit code" "${program_exit_code}" 1
diff "${work_dir}/received" program-tests/exception/expected_calls.txt || exit_code=1

echo "trace: the program sends each line it runs and each variable it changes"
build_program program-tests/trace
check "trace: build exit code" "${build_exit_code}" 0
check "trace: build output" "$(cat "${work_dir}/build-output")" ""
run_program 'ok'
diff "${work_dir}/received" program-tests/trace/expected_calls.txt || exit_code=1
check "trace: exit code" "${program_exit_code}" 0
check "trace: output" "$(cat "${work_dir}/output")" "long 4"

echo "line-limit: after 10,000 lines the program stops sending them and carries on"
build_program program-tests/line-limit
run_program 'ok'
check "line-limit: lines started" "$(grep -c '^@line_started' "${work_dir}/received")" 9999
check "line-limit: lines stopped" "$(grep '^@lines_stopped' "${work_dir}/received" | tr '\t' ' ')" "@lines_stopped 4"
check "line-limit: call" "$(grep '^move' "${work_dir}/received" | tr '\t' ' ')" "move 6"
check "line-limit: output" "$(cat "${work_dir}/output")" "10000"

echo "does-not-compile: the traced build falls back to the plain build's error"
build_program program-tests/does-not-compile
if [ -e "${work_dir}/program/.trace" ]; then
    echo "does-not-compile: the build left .trace in the folder"
    exit_code=1
fi

echo "prints: each echo is sent with its line, and still reaches stdout"
build_program program-tests/prints
check "prints: build exit code" "${build_exit_code}" 0
check "prints: build output" "$(cat "${work_dir}/build-output")" ""
run_program 'ok'
diff "${work_dir}/received" program-tests/prints/expected_calls.txt || exit_code=1
check "prints: exit code" "${program_exit_code}" 0
check "prints: output" "$(cat "${work_dir}/output")" "$(printf 'steps: 2 @[1, 2]\nHello, Nim\nin a proc\n\na\ttab\n@[2, 4, 6]\nwritten')"

rm -r "${work_dir}"
exit ${exit_code}
