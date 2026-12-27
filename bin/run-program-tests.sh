#!/usr/bin/env sh

# Synopsis:
# Test bin/run-program.sh by running the programs in program-tests with a
# stand-in for the caller on the other end of the two named pipes.

# Output:
# One line per test, and the differences for each test that fails.

# Example:
# ./bin/run-program-tests.sh

exit_code=0

# Runs the program, answers each call with the next argument (or "ok" once
# they run out), and compares the calls, the output and the exit code.
check() {
    name="$1"
    program_dir=$(realpath "program-tests/$2")
    expected_calls=$(printf '%b' "$3")
    expected_output="$4"
    expected_exit_code="$5"
    shift 5
    work_dir=$(mktemp -d)
    mkfifo "${work_dir}/calls" "${work_dir}/replies"
    touch "${work_dir}/received"

    # The library opens a pipe for each call and closes it again, so the
    # caller keeps both pipes open for reading and writing.
    exec 3<> "${work_dir}/calls" 4<> "${work_dir}/replies"

    INTEROP_CALLS="${work_dir}/calls" INTEROP_REPLIES="${work_dir}/replies" \
        bin/run-program.sh "${program_dir}" > "${work_dir}/output" 2>&1 &
    pid=$!

    (
        while IFS= read -r line <&3; do
            echo "${line}" >> "${work_dir}/received"
            case "${line}" in @*) continue ;; esac
            printf '%b\n' "${1:-ok}" >&4
            [ $# -gt 0 ] && shift
        done
    ) &
    caller=$!

    wait "${pid}"
    actual_exit_code=$?
    kill "${caller}"
    wait "${caller}" 2> /dev/null
    exec 3<&- 4>&-
    calls=$(cat "${work_dir}/received")
    output=$(cat "${work_dir}/output")

    case "${output}" in
        *"${expected_output}"*) output_matches=true ;;
        *) output_matches=false ;;
    esac

    if [ "${calls}" = "${expected_calls}" ] && [ "${output_matches}" = true ] && [ "${actual_exit_code}" = "${expected_exit_code}" ]; then
        echo "${name}: passed"
    else
        echo "${name}: failed"
        echo "calls: expected '${expected_calls}', got '${calls}'"
        echo "output: expected to find '${expected_output}' in '${output}'"
        echo "exit code: expected ${expected_exit_code}, got ${actual_exit_code}"
        exit_code=1
    fi
}

check "calls carry their lines and replies reach the program" maze \
    '@launched\tprograms.stdout\nprogram_started\t0\nmove\t3\ncan_move\t4\nturn_left\t5' "finished" 3 \
    'ok' 'ok' 'ok\ttrue' 'ok'

check "a false reply takes the other branch" maze \
    '@launched\tprograms.stdout\nprogram_started\t0\nmove\t3\ncan_move\t4\nturn_right\t7' "finished" 3 \
    'ok' 'ok' 'ok\tfalse' 'ok'

check "an error reply stops the program with exit code 1" maze \
    '@launched\tprograms.stdout\nprogram_started\t0\nmove\t3' "" 1 \
    'ok' 'error\tYou walked into a wall'

check "a done reply stops the program with exit code 0" maze \
    '@launched\tprograms.stdout\nprogram_started\t0\nmove\t3' "" 0 \
    'ok' 'done'

check "a syntax error names its line and runs nothing" syntax-error \
    '@launched\tprograms.stdout' "main.nu:3:" 1

exit ${exit_code}
