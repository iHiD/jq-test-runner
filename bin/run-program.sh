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
# - The program's stdout joins its stderr, and jq flushes each output with --unbuffered, so
#   program/relay.awk sees prints in order with the calls.
# - A line that the program writes after the character U+001E goes to INTEROP_CALLS,
#   without that character.
# - The relay sends every other line as @stdout_written, with the line that was running, and passes
#   the text on to stdout. jq's own error messages go to stderr.
# - If bin/build-program.sh wrote a traced copy, that copy runs, and it sends each line as it starts
#   and each variable as it is bound. It includes program/worlds_trace.jq, so the runner's
#   program folder is on jq's search path.

# Errors:
# - relay.awk sends jq's runtime error as @error_raised, with the line that was running.
# - If the caller stops the program for running too long, this script sends a timeout error
#   with the line that was running. relay.awk ignores the caller's SIGTERM, so it can write
#   that line to .build/last_line once jq has gone.

# Output:
# The program's output and exit code are jq's own.

# Example:
# INTEROP_CALLS=calls INTEROP_REPLIES=replies ./bin/run-program.sh path/to/program

if [[ $# -ne 1 ]]; then
    echo "usage: ./bin/run-program.sh path/to/program" >&2
    exit 1
fi

program_dir="$(realpath "$1")"
runner_program_dir="$(realpath "$(dirname "$0")/../program")"
program="${program_dir}/.build/main.jq"
features=(tests.results_per_test tests.task_ids programs.stdout programs.structured_errors)
if [[ -f "${program_dir}/.build/traced.jq" ]]; then
    program="${program_dir}/.build/traced.jq"
    features+=(programs.executed_lines programs.stdout_per_line)
fi

# The program inherits this open end of the calls pipe, so a caller that reads
# the pipe until it closes also reads the program's calls.
if [ -n "${INTEROP_CALLS:-}" ]; then
    exec 9> "${INTEROP_CALLS}"
    (IFS=$'\t'; printf '@launched\t%s\n' "${features[*]}") >&9
fi

if [[ ! -f ${program} ]]; then
    echo "The program hasn't been built. Run bin/build-program.sh first." >&2
    exit 1
fi

: "${INTEROP_CALLS:?}" "${INTEROP_REPLIES:?}"

cd "${program_dir}" || exit 1

line_file="${program_dir}/.build/last_line"
trap 'timed_out=1' TERM

# mawk fills a whole buffer before it reads a line from a pipe, and a call waits for its reply,
# so -W interactive makes it read each line as it arrives.
jq --unbuffered --null-input --raw-input -L "${program_dir}" -L "${runner_program_dir}" --from-file "${program}" \
    < "${INTEROP_REPLIES}" 2>&1 |
    (
        trap '' TERM
        exec mawk -W interactive -v calls="${INTEROP_CALLS}" -v line_file="${line_file}" \
            -f "${runner_program_dir}/relay.awk"
    )
status="${PIPESTATUS[0]}"

if [[ -n ${timed_out:-} ]]; then
    printf '@error_raised\ttimeout\t%s\n' "$(< "${line_file}")" >&9
fi
exit "${status}"
