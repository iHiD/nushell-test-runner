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

# bin/build-program.sh writes the traced copy, if main.nu and the traced copy parse.
features="programs.stdout"
program="main.nu"
if [ -f .worlds-traced/main.nu ]; then
    features="${features}	programs.executed_lines"
    program="$(pwd)/.worlds-traced/main.nu"
fi
features="${features}	programs.structured_errors	programs.stdout_per_line"

# The program inherits this open end of the calls pipe, so a caller that reads
# the pipe until it closes also reads the program's calls.
exec 9> "${INTEROP_CALLS}"
printf '@launched\t%s\n' "${features}" >&9

# NU_BACKTRACE makes an error carry each call that led to it.
# It also changes the message of an error that the program catches itself, so a program with `try` runs without it.
if ! grep -qw try main.nu; then
    export NU_BACKTRACE=1
fi
tracer=""
if [ "${program}" != "main.nu" ]; then
    tracer="use ${support}/worlds_trace.nu *"
fi
# `source` reads main.nu after the `use` lines, so main.nu calls the `print` in worlds_stdout.nu.
exec nu -n -c "use ${support}/worlds_errors.nu
use ${support}/worlds_stdout.nu *
${tracer}
try { source ${program} } catch {|error| worlds_errors report \$error }"
