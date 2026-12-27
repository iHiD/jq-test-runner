#!/usr/bin/env bats

BUILD_SCRIPT="$PWD/bin/build-program.sh"
RUN_SCRIPT="$PWD/bin/run-program.sh"
DATA_DIR='tests/data'

setup() {
    CALLS="$BATS_TEST_TMPDIR/calls"
    # bin/run-program.sh sends this line before the program starts.
    LAUNCHED=$'@launched\ttests.results_per_test\ttests.task_ids\tprograms.stdout\n'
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

    [[ "$(< "$RECEIVED")" == "$LAUNCHED"$'move\t4\nturn_left\t5\ncan_move\t6\nmove\t6' ]]
    [[ "$status" -eq 0 ]]
    [[ "$output" == $'["DEBUG:","Setting off"]\n"Finished"' ]]
}

@test "run-program: a reply reaches the program" {
    "$BUILD_SCRIPT" "$PROGRAM_DIR"
    run_program_with_replies ok ok 'ok\tfalse'

    [[ "$(< "$RECEIVED")" == "$LAUNCHED"$'move\t4\nturn_left\t5\ncan_move\t6' ]]
    [[ "$status" -eq 0 ]]
}

@test "run-program: an error reply stops the program" {
    "$BUILD_SCRIPT" "$PROGRAM_DIR"
    run_program_with_replies 'error\thit_a_wall'

    [[ "$status" -eq 1 ]]
    [[ "$(< "$RECEIVED")" == "$LAUNCHED"$'move\t4' ]]
    [[ "$output" == '["DEBUG:","Setting off"]' ]]
}

@test "run-program: a done reply ends the program" {
    "$BUILD_SCRIPT" "$PROGRAM_DIR"
    run_program_with_replies ok done

    [[ "$status" -eq 0 ]]
    [[ "$(< "$RECEIVED")" == "$LAUNCHED"$'move\t4\nturn_left\t5' ]]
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

    [[ "$(< "$RECEIVED")" == "$LAUNCHED"$'move\t0\nturn_left\t0' ]]
}
