#!/usr/bin/env bash

# Synopsis:
# Test bin/run-program.sh by running the program in program-tests/maze with a
# stand-in for the caller on the other end of the two named pipes.

# Output:
# One line per test, and the differences for each test that fails.

# Example:
# ./bin/run-program-tests.sh

set -uo pipefail

# bin/run-program.sh writes to the program's folder, so the tests run a copy.
# Each program in program-tests/ uses the maze world's library.
function use_program {
  program_dir="$(mktemp -d)"
  cp program-tests/maze/Interop.cfc program-tests/maze/maze.cfs "program-tests/${1}/main.cfs" "${program_dir}"
}
use_program maze
# bin/run-program.sh sends this line before the program starts.
launched=$'@launched\ttests.results_per_test\tprograms.stdout\tprograms.executed_lines\tprograms.stdout_per_line\tprograms.structured_errors\n'
exit_code=0

# Runs the program, answers each call with the next argument (or "ok" once
# they run out), and compares the calls, the output and the exit code.
function check {
  local name="${1}" expected_calls="${2}" expected_output="${3}" expected_exit_code="${4}"
  shift 4
  local work_dir line calls="" output actual_exit_code
  work_dir="$(mktemp -d)"
  mkfifo "${work_dir}/calls" "${work_dir}/replies"

  INTEROP_CALLS="${work_dir}/calls" INTEROP_REPLIES="${work_dir}/replies" \
    bin/run-program.sh "${program_dir}" > "${work_dir}/output" 2>&1 &
  local pid=$!

  # A program with a syntax error never opens the replies pipe, so this end opens it
  # for reading too, which doesn't wait for the other end.
  exec 3< "${work_dir}/calls" 4<> "${work_dir}/replies"
  while IFS= read -r line <&3; do
    calls+="${line}"$'\n'
    [[ "${line}" == @* ]] && continue
    printf '%b\n' "${1:-ok}" >&4
    shift || true
  done
  exec 3<&- 4>&-

  wait "${pid}"
  actual_exit_code=$?
  output="$(cat "${work_dir}/output")"
  # The error tests compare the error's first line only, because BoxLang follows it with its stack.
  [[ -n "${ERROR_OUTPUT:-}" ]] && output="$(grep -oF "${ERROR_OUTPUT}" "${work_dir}/output" | head -n 1)"

  if [[ "${calls}" == "${expected_calls}" && "${output}" == "${expected_output}" && "${actual_exit_code}" == "${expected_exit_code}" ]]; then
    echo "${name}: passed"
  else
    echo "${name}: failed"
    diff <(printf '%s' "${expected_calls}") <(printf '%s' "${calls}")
    diff <(echo "${expected_output}") <(echo "${output}")
    echo "exit code: expected ${expected_exit_code}, got ${actual_exit_code}"
    exit_code=1
  fi
}

check "calls carry their lines and replies reach the program" \
  "${launched}"$'program_started\t1\n@line_started\t3\nmove\t3\n@line_started\t4\ncan_move\t4\n@line_started\t5\nturn_left\t5\n@line_started\t9\n@stdout_written\t9\tfinished\\n\n@line_started\t10\n' "" 3 \
  'ok' 'ok' 'ok\ttrue' 'ok'

check "a false reply takes the other branch" \
  "${launched}"$'program_started\t1\n@line_started\t3\nmove\t3\n@line_started\t4\ncan_move\t4\n@line_started\t7\nturn_right\t7\n@line_started\t9\n@stdout_written\t9\tfinished\\n\n@line_started\t10\n' "" 3 \
  'ok' 'ok' 'ok\tfalse' 'ok'

check "an error reply stops the program with exit code 1" \
  "${launched}"$'program_started\t1\n@line_started\t3\nmove\t3\n' "" 1 \
  'ok' 'error\tYou walked into a wall'

check "a done reply stops the program with exit code 0" \
  "${launched}"$'program_started\t1\n@line_started\t3\nmove\t3\n' "" 0 \
  'ok' 'done'

use_program lines
check "lines and the variables they set are sent in order" \
  "${launched}$(cat program-tests/lines/expected-calls.txt)"$'\n' "" 0 \
  'ok' 'ok\ttrue'

use_program prints
check "each print is sent with its line" \
  "${launched}"$'program_started\t1\n@line_started\t8\n@variable_changed\t3\tn\t1\n@line_started\t4\n@stdout_written\t4\thi 1\\n\n@line_started\t5\n@stdout_written\t8\tg1\\n\n@line_started\t9\n@stdout_written\t9\ta b\n@line_started\t10\n@stdout_written\t10\ttab\\tand back\\\\slash\n@line_started\t11\nmove\t11\n@stdout_written\t11\tafter move\\n\n@line_started\t12\n@stdout_written\t12\tsystem\\n\n@line_started\t13\n@line_started\t14\n@stdout_written\t14\t[\\n    1,\\n  2\\n]\\n\n' "to stderr" 0

use_program runtime-error
ERROR_OUTPUT="You cannot divide by zero." check "a runtime error is sent with its line, type and stack" \
  "${launched}"$'program_started\t1\n@line_started\t7\nmove\t7\n@line_started\t8\n@variable_changed\t3\tn\t2\n@line_started\t4\n@error_raised\truntime\t4\tBoxRuntimeException\tYou cannot divide by zero.\n@error_frame_added\t4\tmain.cfs\tboom\n@error_frame_added\t8\tmain.cfs\t\n' "You cannot divide by zero." 1

use_program thrown-error
ERROR_OUTPUT="went too far" check "a thrown error is sent with the type the program gave it" \
  "${launched}"$'program_started\t1\n@line_started\t3\n@error_raised\truntime\t3\tTooFar\twent too far\n@error_frame_added\t3\tmain.cfs\t\n' "went too far" 1

use_program syntax-error
ERROR_OUTPUT="main.cfs: Line: 4" check "a syntax error is sent with its line and column, and the program doesn't start" \
  "${launched}"$'@error_raised\tsyntax\t4\tParseException\tUnclosed parenthesis [(] on line 4\tstart_column\t5\traw\tUnclosed parenthesis [(] on line 4\\nx = ( 1 + ;\\n    ^\n' "main.cfs: Line: 4" 1

exit ${exit_code}
