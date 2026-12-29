#!/usr/bin/env bash

# Synopsis:
# Check a jq program once, and leave the file that bin/run-program.sh runs.

# Arguments:
# $1: path to the program's directory, which holds main.jq

# Output:
# Writes the file to run to <program-dir>/.build/main.jq, and a copy that reports each line
# as it runs to <program-dir>/.build/traced.jq.
# Prints jq's own message if main.jq doesn't compile, and exits with jq's exit code.
# It also sends each error to the caller as @error_raised, through program/compile_errors.jq.

# Example:
# ./bin/build-program.sh path/to/program

if [[ $# -ne 1 ]]; then
    echo "usage: ./bin/build-program.sh path/to/program" >&2
    exit 1
fi

if [ -n "${INTEROP_CALLS:-}" ]; then
    printf '@launched\ttests.results_per_test\ttests.task_ids\tprograms.stdout\tprograms.structured_errors\tprograms.executed_lines\tprograms.stdout_per_line\n' > "${INTEROP_CALLS}"
fi

program_dir="$(realpath "$1")"
runner_program_dir="$(realpath "$(dirname "$0")/../program")"
build_dir="${program_dir}/.build"

cd "${program_dir}" || exit 1

# jq compiles a program before it reads any input, and runs it once for each input.
# With no input, it compiles the program and runs nothing.
compiles() {
    jq -L "${program_dir}" --from-file "$1" < /dev/null > /dev/null
}

compile_output="$(compiles main.jq 2>&1)"
compile_status=$?
if ((compile_status != 0)); then
    printf '%s\n' "${compile_output}" >&2
    if [ -n "${INTEROP_CALLS:-}" ]; then
        printf '%s\n' "${compile_output}" |
            jq --raw-input --slurp --raw-output --arg dir "${program_dir}" \
                --from-file "${runner_program_dir}/compile_errors.jq" > "${INTEROP_CALLS}"
    fi
    exit "${compile_status}"
fi

mkdir -p "${build_dir}"
cp main.jq "${build_dir}/main.jq"

# The caller's library can rewrite the program, for example to give each call its line number.
# If what it writes doesn't compile, the student's own file runs.
if [[ -f preprocess.jq ]]; then
    if jq --raw-input --slurp --raw-output -L "${program_dir}" --from-file preprocess.jq main.jq > "${build_dir}/rewritten.jq" 2> /dev/null &&
        compiles "${build_dir}/rewritten.jq" 2> /dev/null; then
        cp "${build_dir}/rewritten.jq" "${build_dir}/main.jq"
    fi
fi

# program/trace.jq writes a copy that sends each line as it starts, and each variable as it is bound.
# If that copy doesn't compile, the program runs without them.
traced="${build_dir}/traced.jq"
if ! jq --raw-input --slurp --raw-output --from-file "${runner_program_dir}/trace.jq" "${build_dir}/main.jq" > "${traced}" 2> /dev/null ||
    ! jq -L "${program_dir}" -L "${runner_program_dir}" --from-file "${traced}" < /dev/null > /dev/null 2>&1; then
    rm "${traced}"
fi
