#!/usr/bin/env sh
# Synopsis:
# Check once, before a program's scenarios run, that its main.nu parses.

# Arguments:
# $1: path to the folder that holds main.nu

# Output:
# Nothing if main.nu parses. If it doesn't, the script sends @launched and the
# error as @error_raised on the calls pipe, writes Nushell's own error to
# stderr, and exits with 1, so the engine runs no scenario.

# Example:
# INTEROP_CALLS=path/to/calls INTEROP_REPLIES=path/to/replies ./bin/build-program.sh path/to/program/folder/

if [ -z "$1" ]; then
    echo "usage: ./bin/build-program.sh path/to/program/folder/"
    exit 1
fi

support=$(cd "$(dirname "$0")/../program-support" && pwd)
cd "$1" || exit 1

# Parsing `use maze.nu` must not reach the caller, so the check runs with no pipes.
# The check reads the student's own main.nu, so a parse error names the student's columns.
if error=$(env -u INTEROP_CALLS -u INTEROP_REPLIES nu -n "${support}/check.nu"); then
    exit 0
fi
if [ -n "${INTEROP_CALLS:-}" ]; then
    printf '@launched\tprograms.stdout\tprograms.structured_errors\n%s\n' "${error}" > "${INTEROP_CALLS}"
fi
exit 1
