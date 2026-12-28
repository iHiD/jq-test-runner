#!/usr/bin/env bats

BUILD_SCRIPT="$PWD/bin/build-program.sh"
RUN_SCRIPT="$PWD/bin/run-program.sh"
DATA_DIR='tests/data'

setup() {
    CALLS="$BATS_TEST_TMPDIR/calls"
    # bin/run-program.sh sends this line before the program starts.
    LAUNCHED=$'@launched\ttests.results_per_test\ttests.task_ids\tprograms.stdout\tprograms.executed_lines\tprograms.stdout_per_line\n'
    REPLIES="$BATS_TEST_TMPDIR/replies"
    RECEIVED="$BATS_TEST_TMPDIR/received"
    PROGRAM_DIR="$BATS_TEST_TMPDIR/program"
    mkfifo "$CALLS" "$REPLIES"
    cp -r "$DATA_DIR/program_maze" "$PROGRAM_DIR"
}

# Stands in for the caller: runs the program, records each line it sends on the
# calls pipe, and answers with the given replies in order.
run_program_with_replies() {
    local replies=("$@")
    (
        exec 3< "$CALLS" 4> "$REPLIES"
        i=0
        while IFS= read -r line <&3; do
            echo "$line" >> "$RECEIVED"
            [[ "$line" == @* ]] && continue
            printf '%b\n' "${replies[i++]}" >&4
        done
    ) &
    INTEROP_CALLS="$CALLS" INTEROP_REPLIES="$REPLIES" run "$RUN_SCRIPT" "$PROGRAM_DIR"
    wait
}

# What reached the caller, without the line, variable and stdout events.
calls_received() {
    grep -v -e '^@line_started' -e '^@variable_changed' -e '^@stdout_written' "$RECEIVED"
}

@test "build-program: a program that compiles builds with no output" {
    run "$BUILD_SCRIPT" "$PROGRAM_DIR"

    [[ "$status" -eq 0 ]]
    [[ -z "$output" ]]
}

@test "build-program: a syntax error fails the build and names its line" {
    cp -r "$DATA_DIR/program_syntax_error" "$BATS_TEST_TMPDIR/syntax_error"
    run "$BUILD_SCRIPT" "$BATS_TEST_TMPDIR/syntax_error"

    [[ "$status" -eq 3 ]]
    [[ "$output" == *"syntax error"*"at <top-level>, line 3"* ]]
}

@test "run-program: a program that has not been built does not run" {
    run "$RUN_SCRIPT" "$PROGRAM_DIR"

    [[ "$status" -eq 1 ]]
    [[ "$output" == *"hasn't been built"* ]]
}

@test "run-program: the calls reach the caller with their lines" {
    "$BUILD_SCRIPT" "$PROGRAM_DIR"
    run_program_with_replies ok ok 'ok\ttrue' ok

    [[ "$(calls_received)" == "$LAUNCHED"$'move\t4\nturn_left\t5\ncan_move\t6\nmove\t6' ]]
    [[ "$status" -eq 0 ]]
    [[ "$output" == $'["DEBUG:","Setting off"]\n"Finished"' ]]
}

@test "run-program: a reply reaches the program" {
    "$BUILD_SCRIPT" "$PROGRAM_DIR"
    run_program_with_replies ok ok 'ok\tfalse'

    [[ "$(calls_received)" == "$LAUNCHED"$'move\t4\nturn_left\t5\ncan_move\t6' ]]
    [[ "$status" -eq 0 ]]
}

@test "run-program: an error reply stops the program" {
    "$BUILD_SCRIPT" "$PROGRAM_DIR"
    run_program_with_replies 'error\thit_a_wall'

    [[ "$status" -eq 1 ]]
    [[ "$(calls_received)" == "$LAUNCHED"$'move\t4' ]]
    [[ "$output" == '["DEBUG:","Setting off"]' ]]
}

@test "run-program: a done reply ends the program" {
    "$BUILD_SCRIPT" "$PROGRAM_DIR"
    run_program_with_replies ok done

    [[ "$status" -eq 0 ]]
    [[ "$(calls_received)" == "$LAUNCHED"$'move\t4\nturn_left\t5' ]]
}

@test "run-program: an error at run time keeps jq's message and exit code" {
    printf 'include "maze";\n\nmove\n| {a: 1}\n| .a.b\n' > "$PROGRAM_DIR/main.jq"
    "$BUILD_SCRIPT" "$PROGRAM_DIR"
    run_program_with_replies ok

    [[ "$status" -eq 5 ]]
    [[ "$output" == *'Cannot index number with string'* ]]
}

@test "run-program: without preprocess.jq the calls have line 0" {
    mv "$PROGRAM_DIR/preprocess.jq" "$BATS_TEST_TMPDIR/"
    "$BUILD_SCRIPT" "$PROGRAM_DIR"
    run_program_with_replies ok done

    [[ "$(calls_received)" == "$LAUNCHED"$'move\t0\nturn_left\t0' ]]
}

@test "run-program: each line is sent as it starts, with the variables it binds" {
    cp tests/data/program_trace/main.jq "$PROGRAM_DIR/main.jq"
    "$BUILD_SCRIPT" "$PROGRAM_DIR"
    run_program_with_replies ok ok ok 'ok\ttrue' ok

    expected=(
        $'@line_started\t9' $'@stdout_written\t9\t["DEBUG:","Setting off"]\\n' $'@line_started\t10'
        $'@variable_changed\t3\tn\t2' $'@line_started\t4' $'@line_started\t5' $'move\t5' $'@line_started\t6'
        $'@variable_changed\t3\tn\t1' $'@line_started\t4' $'@line_started\t5' $'move\t5' $'@line_started\t6'
        $'@variable_changed\t3\tn\t0' $'@line_started\t4'
        $'@variable_changed\t10\tsteps\t"Setting off"' $'@line_started\t11' $'turn_left\t11'
        $'@line_started\t12'
        $'@variable_changed\t12\ti\t0' $'@line_started\t13'
        $'@variable_changed\t12\ti\t1' $'@line_started\t13'
        $'@variable_changed\t12\ti\t2' $'@line_started\t13'
        $'@line_started\t14' $'can_move\t14' $'move\t14'
        $'@line_started\t15'
    )
    [[ "$(< "$RECEIVED")" == "$LAUNCHED$(IFS=$'\n'; echo "${expected[*]}")" ]]
    [[ "$status" -eq 0 ]]
    [[ "$output" == '["DEBUG:","Setting off"]' ]]
}

@test "run-program: a traced program gives the same output as the student's own" {
    cp tests/data/program_trace/syntax.jq "$PROGRAM_DIR/main.jq"
    expected="$(jq --null-input --compact-output --from-file "$PROGRAM_DIR/main.jq")"
    "$BUILD_SCRIPT" "$PROGRAM_DIR"
    run_program_with_replies

    [[ -f "$PROGRAM_DIR/.build/traced.jq" ]]
    [[ "$status" -eq 0 ]]
    [[ "$(jq --compact-output . <<< "$output")" == "$expected" ]]
}

@test "run-program: after 10,000 lines the lines stop being sent" {
    printf 'include "maze";\n\nrange(6000)\n| . + 1\n| empty\n' > "$PROGRAM_DIR/main.jq"
    "$BUILD_SCRIPT" "$PROGRAM_DIR"
    run_program_with_replies

    [[ "$status" -eq 0 ]]
    [[ "$(grep -c '^@line_started' "$RECEIVED")" -eq 10000 ]]
    [[ "$(grep '^@lines_stopped' "$RECEIVED")" == $'@lines_stopped\t5' ]]
}

@test "run-program: each print is sent with the line that was running" {
    printf 'include "maze";\n\n"Setting off" | debug\n| move\n| ("a\\tb" | stderr)\n| turn_left\n| {x: 1}\n' > "$PROGRAM_DIR/main.jq"
    "$BUILD_SCRIPT" "$PROGRAM_DIR"
    run_program_with_replies ok ok

    expected=(
        $'@stdout_written\t3\t["DEBUG:","Setting off"]\\n'
        $'@stdout_written\t5\ta\\tb'
        $'@stdout_written\t7\t{\\n'
        $'@stdout_written\t7\t  "x": 1\\n'
        $'@stdout_written\t7\t}\\n'
    )
    [[ "$(grep '^@stdout_written' "$RECEIVED")" == "$(IFS=$'\n'; echo "${expected[*]}")" ]]
    [[ "$status" -eq 0 ]]
    [[ "$output" == $'["DEBUG:","Setting off"]\na\tb{\n  "x": 1\n}' ]]
}
