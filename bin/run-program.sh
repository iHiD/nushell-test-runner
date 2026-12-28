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

# The program inherits this open end of the calls pipe, so a caller that reads
# the pipe until it closes also reads the program's calls.
exec 9> "${INTEROP_CALLS}"
printf '@launched\tprograms.stdout\tprograms.stdout_per_line\n' >&9

# `source` reads main.nu after the `use`, so main.nu calls the `print` in worlds_stdout.nu.
exec nu -n -c "use ${support}/worlds_stdout.nu *
source main.nu"
