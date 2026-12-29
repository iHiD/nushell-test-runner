#!/usr/bin/env sh

# Synopsis:
# Test bin/build-program.sh and bin/run-program.sh by building and running the
# programs in program-tests with a stand-in for the caller on the other end of
# the two named pipes.

# Output:
# One line per test, and the differences for each test that fails.

# Example:
# ./bin/run-program-tests.sh

exit_code=0

# Builds and runs a copy of the program in program-tests/$1, and answers each call with the next
# argument (or "ok" once they run out). It sets calls, output and actual_exit_code.
run_program() {
    work_dir=$(mktemp -d)
    program_dir="${work_dir}/program"
    cp -R "program-tests/$1" "${program_dir}"
    shift
    mkfifo "${work_dir}/calls" "${work_dir}/replies"
    touch "${work_dir}/received"

    # The library opens a pipe for each call and closes it again, so the
    # caller keeps both pipes open for reading and writing.
    exec 3<> "${work_dir}/calls" 4<> "${work_dir}/replies"

    # As the engine does, the program runs only if it built.
    (
        export INTEROP_CALLS="${work_dir}/calls" INTEROP_REPLIES="${work_dir}/replies"
        bin/build-program.sh "${program_dir}" && exec bin/run-program.sh "${program_dir}"
    ) > "${work_dir}/output" 2>&1 &
    pid=$!

    (
        while IFS= read -r line <&3; do
            [ "${line}" = "@tests_finished" ] && break
            printf '%s\n' "${line}" >> "${work_dir}/received"
            case "${line}" in @*) continue ;; esac
            printf '%b\n' "${1:-ok}" >&4
            [ $# -gt 0 ] && shift
        done
    ) &
    caller=$!

    wait "${pid}"
    actual_exit_code=$?
    # The caller stops at this line, once it has read everything the program sent.
    printf '@tests_finished\n' >&3
    wait "${caller}"
    exec 3<&- 4>&-
    calls=$(cat "${work_dir}/received")
    output=$(cat "${work_dir}/output")
}

# Runs the program with the replies after the first four arguments, and
# compares the calls, the output and the exit code.
check() {
    name="$1"
    expected_calls=$(printf '%b' "$3")
    expected_output="$4"
    expected_exit_code="$5"
    program="$2"
    shift 5
    run_program "${program}" "$@"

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

# Compares one value worked out from the last run with what a test expects.
check_value() {
    if [ "$2" = "$(printf '%b' "$3")" ]; then
        echo "$1: passed"
    else
        echo "$1: failed"
        echo "expected '$(printf '%b' "$3")', got '$2'"
        exit_code=1
    fi
}

launched='@launched\tprograms.stdout\tprograms.structured_errors'

check "calls carry their lines and replies reach the program" maze \
    "${launched}"'\nprogram_started\t0\nmove\t3\ncan_move\t4\nturn_left\t5' "finished" 3 \
    'ok' 'ok' 'ok\ttrue' 'ok'

check "a false reply takes the other branch" maze \
    "${launched}"'\nprogram_started\t0\nmove\t3\ncan_move\t4\nturn_right\t7' "finished" 3 \
    'ok' 'ok' 'ok\tfalse' 'ok'

check "an error reply stops the program with exit code 1" maze \
    "${launched}"'\nprogram_started\t0\nmove\t3' "" 1 \
    'ok' 'error\tYou walked into a wall'

check "a done reply stops the program with exit code 0" maze \
    "${launched}"'\nprogram_started\t0\nmove\t3' "" 0 \
    'ok' 'done'

check "a syntax error is sent with its place, and nothing runs" syntax-error \
    "${launched}"'\n@error_raised\tsyntax\t3\tnu::parser::unexpected_eof\tUnexpected end of code.\tfile\tmain.nu\tstart_column\t17\tend_line\t4\tend_column\t1' "main.nu:3:" 1

check "a type error is a compile error, and nothing runs" type-error \
    "${launched}"'\n@error_raised\tcompile\t3\tnu::parser::type_mismatch\tType mismatch.\tfile\tmain.nu\tstart_column\t18\tend_line\t3\tend_column\t23' "main.nu:3:" 1

check "a runtime error is sent with each call that led to it" runtime-error \
    "${launched}"'\nprogram_started\t0\nmove\t8\n@error_raised\truntime\t4\tnu::shell::division_by_zero\tDivision by zero.\tfile\tmain.nu\tstart_column\t6\tend_line\t4\tend_column\t7\n@error_frame_added\t4\tmain.nu\tsteps-per-turn\n@error_frame_added\t9\tmain.nu\twalk\n@error_frame_added\t12\tmain.nu\t' "Division by zero." 1

check "a program that catches its own errors sees their own messages" caught-error \
    "${launched}"'\n@error_raised\truntime\t6\tnu::shell::access_beyond_end\tRow number too large (max: 1).\tfile\tmain.nu\tstart_column\t13\tend_line\t6\tend_column\t14\n@error_frame_added\t6\tmain.nu\t' "Division by zero." 1

exit ${exit_code}
