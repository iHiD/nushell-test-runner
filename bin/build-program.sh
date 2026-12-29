#!/usr/bin/env sh
# Synopsis:
# Check that a program's main.nu parses, and write its traced copy, once
# before its scenarios run.

# Arguments:
# $1: path to the folder that holds main.nu

# Output:
# Nothing if main.nu parses. If it doesn't, the script sends @launched and the
# error as @error_raised on the calls pipe, writes Nushell's own error to
# stderr, and exits with 1, so the engine runs no scenario.
# If the traced copy doesn't parse, there is no traced copy, and
# bin/run-program.sh runs main.nu as it is.

# Example:
# INTEROP_CALLS=path/to/calls INTEROP_REPLIES=path/to/replies ./bin/build-program.sh path/to/program/folder/

if [ -z "$1" ]; then
    echo "usage: ./bin/build-program.sh path/to/program/folder/"
    exit 1
fi

support=$(cd "$(dirname "$0")/../program-support" && pwd)
cd "$1" || exit 1

# Parsing `use maze.nu` must not reach the caller, so the rewriter and the check run with no pipes.
# The traced copy goes in a folder of its own, with the world's files, so that its `use` lines find them.
# trace.nu fails if main.nu doesn't parse, or the traced copy doesn't.
traced=.worlds-traced
staging=$(mktemp -d)
cp -R ./. "${staging}/"
rm -r "${staging:?}/${traced}" 2> /dev/null
if env -u INTEROP_CALLS -u INTEROP_REPLIES nu -n "${support}/trace.nu" main.nu "${staging}/main.nu" > /dev/null 2>&1; then
    rm -r "${traced}" 2> /dev/null
    mv "${staging}" "${traced}"
    exit 0
fi
rm -r "${staging}"

# If the traced copy failed, the check finds out whether main.nu itself parses.
# It reads the student's own main.nu, so a parse error names the student's columns.
if ! error=$(env -u INTEROP_CALLS -u INTEROP_REPLIES nu -n "${support}/check.nu"); then
    if [ -n "${INTEROP_CALLS:-}" ]; then
        printf '@launched\tprograms.stdout\tprograms.structured_errors\tprograms.stdout_per_line\n%s\n' "${error}" > "${INTEROP_CALLS}"
    fi
    exit 1
fi
exit 0
