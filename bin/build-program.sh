#!/usr/bin/env sh
# Synopsis:
# Write the traced copy of a program once, before its scenarios run.

# Arguments:
# $1: path to the folder that holds main.nu

# Output:
# Nothing. If main.nu doesn't parse, or the traced copy doesn't, there is no
# traced copy, and bin/run-program.sh runs main.nu as it is.

# Example:
# ./bin/build-program.sh path/to/program/folder/

if [ -z "$1" ]; then
    echo "usage: ./bin/build-program.sh path/to/program/folder/"
    exit 1
fi

support=$(cd "$(dirname "$0")/../program-support" && pwd)
cd "$1" || exit 1

# The traced copy goes in a folder of its own, with the world's files, so that its `use` lines find them.
# Parsing `use maze.nu` must not reach the caller, so the checks and the rewriter run with no pipes.
traced=.worlds-traced
staging=$(mktemp -d)
cp -R ./. "${staging}/"
rm -r "${staging:?}/${traced}" 2> /dev/null
quietly() { env -u INTEROP_CALLS -u INTEROP_REPLIES "$@" > /dev/null 2>&1; }
checked() { env -u INTEROP_CALLS -u INTEROP_REPLIES nu -n -c "$1" 2> /dev/null | grep -q true; }
if checked 'nu-check main.nu' &&
    quietly nu -n "${support}/trace.nu" main.nu "${staging}/main.nu" &&
    checked "use ${support}/worlds_trace.nu *; nu-check ${staging}/main.nu"; then
    rm -r "${traced}" 2> /dev/null
    mv "${staging}" "${traced}"
else
    rm -r "${staging}"
fi
exit 0
