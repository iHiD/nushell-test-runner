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

launched='@launched\tprograms.stdout\tprograms.executed_lines\tprograms.structured_errors\tprograms.stdout_per_line'
untraced='@launched\tprograms.stdout\tprograms.structured_errors\tprograms.stdout_per_line'

check "calls carry their lines and replies reach the program" maze \
    "${launched}"'\nprogram_started\t0\n@line_started\t3\nmove\t3\n@line_started\t4\ncan_move\t4\n@line_started\t5\nturn_left\t5\n@line_started\t9\n@stdout_written\t9\tfinished\\n\n@line_started\t10' "" 3 \
    'ok' 'ok' 'ok\ttrue' 'ok'

check "a false reply takes the other branch" maze \
    "${launched}"'\nprogram_started\t0\n@line_started\t3\nmove\t3\n@line_started\t4\ncan_move\t4\n@line_started\t7\nturn_right\t7\n@line_started\t9\n@stdout_written\t9\tfinished\\n\n@line_started\t10' "" 3 \
    'ok' 'ok' 'ok\tfalse' 'ok'

check "an error reply stops the program with exit code 1" maze \
    "${launched}"'\nprogram_started\t0\n@line_started\t3\nmove\t3' "" 1 \
    'ok' 'error\tYou walked into a wall'

check "a done reply stops the program with exit code 0" maze \
    "${launched}"'\nprogram_started\t0\n@line_started\t3\nmove\t3' "" 0 \
    'ok' 'done'

check "a syntax error is sent with its place, and nothing runs" syntax-error \
    "${untraced}"'\n@error_raised\tsyntax\t3\tnu::parser::unexpected_eof\tUnexpected end of code.\tfile\tmain.nu\tstart_column\t17\tend_line\t4\tend_column\t1' "main.nu:3:" 1

check "a type error is a compile error, and nothing runs" type-error \
    "${untraced}"'\n@error_raised\tcompile\t3\tnu::parser::type_mismatch\tType mismatch.\tfile\tmain.nu\tstart_column\t18\tend_line\t3\tend_column\t23' "main.nu:3:" 1

check "a runtime error has the student's columns and each call that led to it" runtime-error \
    "${launched}"'\nprogram_started\t0\n@line_started\t12\n@variable_changed\t7\tturns\t0\n@line_started\t8\nmove\t8\n@line_started\t9\n@variable_changed\t3\tturns\t0\n@line_started\t4\n@error_raised\truntime\t4\tnu::shell::division_by_zero\tDivision by zero.\tfile\tmain.nu\tstart_column\t6\tend_line\t4\tend_column\t7\n@error_frame_added\t4\tmain.nu\tsteps-per-turn\n@error_frame_added\t9\tmain.nu\twalk\n@error_frame_added\t12\tmain.nu\t' "Division by zero." 1

check "a program that catches its own errors sees their own messages" caught-error \
    "${launched}"'\n@line_started\t4\n@line_started\t2\n@line_started\t1\n@variable_changed\t4\terror\tDivision by zero.\n@variable_changed\t4\tmessage\t"Division by zero."\n@line_started\t5\n@stdout_written\t5\tDivision by zero.\\n\n@line_started\t6\n@error_raised\truntime\t6\tnu::shell::access_beyond_end\tRow number too large (max: 1).\tfile\tmain.nu\tstart_column\t13\tend_line\t6\tend_column\t14\n@error_frame_added\t6\tmain.nu\t' "" 1

check "lines report their variables, and a function's lines come before the line that called it" lines \
    "${launched}"'\nprogram_started\t0\n@line_started\t10\n@variable_changed\t3\tsteps\t2\n@line_started\t4\n@variable_changed\t4\ti\t1\n@line_started\t5\nmove\t5\n@variable_changed\t4\ti\t2\n@line_started\t5\nmove\t5\n@line_started\t7\n@variable_changed\t10\twalked\t4\n@line_started\t11\nmove\t11\nturn_left\t11\n@line_started\t12\n@variable_changed\t12\ttotal\t0\n@line_started\t13\n@variable_changed\t13\ttotal\t4\n@line_started\t14\n@variable_changed\t14\tn\t1\n@line_started\t14\n@variable_changed\t14\tn\t2\n@line_started\t14\n@variable_changed\t14\tdoubled\t[2, 4]\n@line_started\t15\n@stdout_written\t15\ttotal 4\\n' "" 0

run_program long-loop
check_value "lines stop after 10,000" "$(grep -c '^@line_started' "${work_dir}/received")" 10000
check_value "the limit is sent once" "$(grep '^@lines_stopped' "${work_dir}/received")" '@lines_stopped\t5'
check_value "calls still reach the caller after the limit" "$(tail -n 1 "${work_dir}/received")" 'move\t7'

check "each print is sent with its line, and stderr is left alone" prints \
    "${launched}"'\nprogram_started\t0\n@line_started\t7\n@variable_changed\t3\tname\t"maze"\n@line_started\t4\n@stdout_written\t4\thello maze\\n\n@line_started\t8\nmove\t8\n@line_started\t9\n@stdout_written\t9\ta\\nb\\n\n@stdout_written\t9\tno new line\n@line_started\t10\n@stdout_written\t10\t╭───┬───╮\\n│ 0 │ 1 │\\n│ 1 │ 2 │\\n╰───┴───╯\\n\n@line_started\t11\n@line_started\t12\n@stdout_written\t12\ttab\\there\\n' "to stderr" 0
check_value "nothing printed reaches stdout" "$(grep -v 'to stderr' "${work_dir}/output")" ''

exit ${exit_code}
