#!/usr/bin/env sh
# Synopsis:
# Run a program once.
# The program talks to its caller over the two named pipes in INTEROP_CALLS and INTEROP_REPLIES.

# Arguments:
# $1: path to the folder that holds main.nu

# Output:
# The program's own output and exit code.

# Example:
# INTEROP_CALLS=path/to/calls INTEROP_REPLIES=path/to/replies ./bin/run-program.sh path/to/program/folder/

if [ -z "$1" ]; then
    echo "usage: ./bin/run-program.sh path/to/program/folder/"
    exit 1
fi

support=$(cd "$(dirname "$0")/../program-support" && pwd)
cd "$1" || exit 1

# With no caller, the program runs as it is.
if [ -z "${INTEROP_CALLS:-}" ]; then
    exec nu -n main.nu
fi

# The traced copy goes in a folder of its own, with the world's files, so that its `use` lines find them.
# Parsing `use maze.nu` must not reach the caller, so the checks and the rewriter run with no pipes.
# If the student's file doesn't parse, or the traced copy doesn't, the program runs as it is.
features="programs.stdout"
program="main.nu"
traced=$(mktemp -d)
cp -R ./. "${traced}/"
quietly() { env -u INTEROP_CALLS -u INTEROP_REPLIES "$@" 2> /dev/null; }
if quietly nu -n -c 'nu-check main.nu' | grep -q true &&
    quietly nu -n "${support}/trace.nu" main.nu "${traced}/main.nu" &&
    quietly nu -n -c "use ${support}/worlds_trace.nu *; nu-check ${traced}/main.nu" | grep -q true; then
    features="${features}	programs.executed_lines"
    program="${traced}/main.nu"
fi

# The program inherits this open end of the calls pipe, so a caller that reads
# the pipe until it closes also reads the program's calls.
exec 9> "${INTEROP_CALLS}"
printf '@launched\t%s\n' "${features}" >&9

if [ "${program}" = "main.nu" ]; then
    exec nu -n main.nu
fi
exec nu -n -c "use ${support}/worlds_trace.nu *
source ${program}"
