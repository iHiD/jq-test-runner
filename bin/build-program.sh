#!/usr/bin/env bash

# Synopsis:
# Check a jq program once, and leave the file that bin/run-program.sh runs.

# Arguments:
# $1: path to the program's directory, which holds main.jq

# Output:
# Writes the file to run to <program-dir>/.build/main.jq.
# Prints jq's own message if main.jq doesn't compile, and exits with jq's exit code.

# Example:
# ./bin/build-program.sh path/to/program

if [[ $# -ne 1 ]]; then
    echo "usage: ./bin/build-program.sh path/to/program" >&2
    exit 1
fi

if [ -n "${INTEROP_CALLS:-}" ]; then
    printf '@launched\ttests.results_per_test\ttests.task_ids\tprograms.stdout\n' > "${INTEROP_CALLS}"
fi

program_dir="$(realpath "$1")"
build_dir="${program_dir}/.build"

cd "${program_dir}" || exit 1

# jq compiles a program before it reads any input, and runs it once for each input.
# With no input, it compiles the program and runs nothing.
compiles() {
    jq -L "${program_dir}" --from-file "$1" < /dev/null > /dev/null
}

compiles main.jq || exit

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
