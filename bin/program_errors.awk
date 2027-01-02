# Synopsis:
# Turn the errors in Nim's output into error_raised and error_frame_added events, one per line on the output.

# Usage:
# awk -v mode=compile -f bin/program_errors.awk compiler-output
#   One event for each error the compiler printed, such as
#   main.nim(4, 3) Error: undeclared identifier: 'jump'
# awk -v mode=runtime -f bin/program_errors.awk error-output
#   The exception that nothing caught, or the signal, then the places in main.nim in the traceback.

function escape(field) {
    gsub(/\\/, "\\\\", field)
    gsub(/\t/, "\\t", field)
    gsub(/\r/, "\\r", field)
    gsub(/\n/, "\\n", field)
    return field
}

function basename(path) {
    sub(/.*\//, "", path)
    return path
}

mode == "compile" && /^[^ (]+\.nim\([0-9]+, [0-9]+\) Error: / {
    errors++
    file = $0
    sub(/\(.*/, "", file)
    position = $0
    sub(/^[^(]*\(/, "", position)
    sub(/\).*/, "", position)
    split(position, numbers, ", ")
    files[errors] = basename(file)
    lines[errors] = numbers[1]
    columns[errors] = numbers[2]
    messages[errors] = substr($0, index($0, ") Error: ") + 9)
    raws[errors] = $0
    next
}

mode == "compile" && errors > 0 && !/^[^ (]+\.nim\([0-9]+, [0-9]+\) [A-Z][a-z]+: / {
    raws[errors] = raws[errors] "\n" $0
}

mode == "compile" {
    output = output (output == "" ? "" : "\n") $0
    next
}

# The traceback lists the calls outermost first, such as "main.nim(7)       count".
mode == "runtime" && /^[^ (]+\.nim\([0-9]+\) +[^ ]+$/ {
    raw = raw (raw == "" ? "" : "\n") $0
    file = $0
    sub(/\(.*/, "", file)
    if (basename(file) == "main.nim") {
        line = $0
        sub(/^[^(]*\(/, "", line)
        sub(/\).*/, "", line)
        name = $0
        sub(/^.*\) +/, "", name)
        frames++
        frame_lines[frames] = line
        frame_names[frames] = name
    }
    next
}

mode == "runtime" && /^Error: unhandled exception: / {
    raw = raw (raw == "" ? "" : "\n") $0
    message = substr($0, length("Error: unhandled exception: ") + 1)
    error_type = ""
    if (match(message, / \[[A-Za-z0-9_]+\]$/)) {
        error_type = substr(message, RSTART + 2, RLENGTH - 3)
        message = substr(message, 1, RSTART - 1)
    }
    found = 1
    next
}

mode == "runtime" && /^SIG[A-Z]+: / {
    raw = raw (raw == "" ? "" : "\n") $0
    error_type = substr($0, 1, index($0, ":") - 1)
    message = substr($0, index($0, ": ") + 2)
    found = 1
    next
}

END {
    if (mode == "compile") {
        for (i = 1; i <= errors; i++) {
            print "@error_raised\tcompile\t" lines[i] "\t\t" escape(messages[i]) "\tfile\t" escape(files[i]) "\tstart_column\t" columns[i] "\traw\t" escape(raws[i])
        }
        if (errors == 0 && output != "") print "@error_raised\tcompile\t\t\t" escape(output)
    }
    if (mode == "runtime" && found) {
        line = frames > 0 ? frame_lines[frames] : ""
        event = "@error_raised\truntime\t" line "\t" escape(error_type) "\t" escape(message)
        if (frames > 0) event = event "\tfile\tmain.nim"
        print event "\traw\t" escape(raw)
        for (i = frames; i >= 1; i--) {
            print "@error_frame_added\t" frame_lines[i] "\tmain.nim\t" escape(frame_names[i])
        }
    }
}
