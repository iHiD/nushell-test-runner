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
printf '@launched\tprograms.stdout\tprograms.structured_errors\n' >&9

# Parsing `use maze.nu` must not reach the caller, so the check runs with no pipes.
env -u INTEROP_CALLS -u INTEROP_REPLIES nu -n "${support}/check.nu" >&9 || exit 1

# NU_BACKTRACE makes an error carry each call that led to it.
# It also changes the message of an error that the program catches itself, so a program with `try` runs without it.
if ! grep -qw try main.nu; then
    export NU_BACKTRACE=1
fi
exec nu -n -c "use ${support}/worlds_errors.nu
try { source main.nu } catch {|error| worlds_errors report \$error }"
