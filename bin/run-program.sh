#!/usr/bin/env bash

# Synopsis:
# Run the jq program that bin/build-program.sh prepared, once, connected to a caller
# on the other end of two named pipes.

# Arguments:
# $1: path to the program's directory

# Environment:
# INTEROP_CALLS: path of the pipe that takes the program's calls
# INTEROP_REPLIES: path of the pipe that the replies come back on

# A jq program can't open a file, so this script connects the pipes to it:
# - The program's input is INTEROP_REPLIES. It reads one reply with `input`.
# - A line that the program writes to stderr after the character U+001E goes to INTEROP_CALLS,
#   without that character. Everything else on stderr stays on stderr.

# Output:
# The program's output and exit code are jq's own.

# Example:
# INTEROP_CALLS=calls INTEROP_REPLIES=replies ./bin/run-program.sh path/to/program

if [[ $# -ne 1 ]]; then
    echo "usage: ./bin/run-program.sh path/to/program" >&2
    exit 1
fi

# The program inherits this open end of the calls pipe, so a caller that reads
# the pipe until it closes also reads the program's calls.
if [ -n "${INTEROP_CALLS:-}" ]; then
    exec 9> "${INTEROP_CALLS}"
    printf '@launched\ttests.results_per_test\ttests.task_ids\tprograms.stdout\n' >&9
fi

program_dir="$(realpath "$1")"
program="${program_dir}/.build/main.jq"

if [[ ! -f ${program} ]]; then
    echo "The program hasn't been built. Run bin/build-program.sh first." >&2
    exit 1
fi

: "${INTEROP_CALLS:?}" "${INTEROP_REPLIES:?}"

cd "${program_dir}" || exit 1

forward_calls() {
    local marker=$'\x1e' line
    while IFS= read -r line || [[ -n ${line} ]]; do
        if [[ ${line} == *"${marker}"* ]]; then
            printf '%s' "${line%%"${marker}"*}" >&2
            printf '%s\n' "${line#*"${marker}"}" >&3
        else
            printf '%s\n' "${line}" >&2
        fi
    done
}

{
    jq --null-input --raw-input -L "${program_dir}" --from-file "${program}" \
        2>&1 >&4 3>&- 4>&- < "${INTEROP_REPLIES}" | forward_calls 4>&-
    exit "${PIPESTATUS[0]}"
} 3> "${INTEROP_CALLS}" 4>&1
