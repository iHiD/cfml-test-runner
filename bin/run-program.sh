#!/usr/bin/env bash

# Synopsis:
# Run a student's program once.

# Arguments:
# $1: path to the folder that holds main.cfs

# Environment:
# INTEROP_CALLS: path of the named pipe the program writes its calls to
# INTEROP_REPLIES: path of the named pipe the program reads the replies from

# Output:
# The program's own output, error output and exit code.

# Example:
# ./bin/run-program.sh path/to/program/folder/

set -euo pipefail

if [[ $# -lt 1 || -z "$1" ]]; then
  echo "usage: ./bin/run-program.sh path/to/program/folder/"
  exit 1
fi

# The program inherits this open end of the calls pipe, so a caller that reads
# the pipe until it closes also reads the program's calls.
if [ -n "${INTEROP_CALLS:-}" ]; then
    exec 9> "${INTEROP_CALLS}"
    printf '@launched\ttests.results_per_test\tprograms.stdout\n' >&9
fi

input_dir="$(realpath "$1")"
cd "${input_dir}"

# BoxLang needs a home directory it can write to.
# It keeps the classes it compiles there, so a second run of the same program compiles nothing.
export BOXLANG_HOME="${input_dir}/.boxlang"
if [[ ! -d "${BOXLANG_HOME}" ]]; then
  cp -R ~/.boxlang "${BOXLANG_HOME}.$$"
  mv "${BOXLANG_HOME}.$$" "${BOXLANG_HOME}"
fi

# Avoid JVM DNS lookup issue on Alpine
echo "127.0.0.1 ${HOSTNAME:-localhost}" > "${BOXLANG_HOME}/hosts"
export JAVA_OPTS="-Djdk.net.hosts.file=${BOXLANG_HOME}/hosts"

exec boxlang main.cfs
