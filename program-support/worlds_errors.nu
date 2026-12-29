# Turns Nushell's errors into @error_raised and @error_frame_added events.

# Parser codes for code that can't be read at all. Every other parser code is a compile error, such as a type mismatch.
const SYNTAX_CODES = [
  extra_tokens extra_token_after_closing_delimiter unexpected_eof unclosed_delimiter unbalanced_delimiter
  incomplete_math_expression expected_keyword unexpected_keyword unknown_operator parse_mismatch
  parse_mismatch_with_full_string_msg parse_mismatch_with_did_you_mean invalid_binary_string non_utf
  shell_andand shell_oror shell_err shell_outerr
]

def escape [] {
  into string | str replace -a '\' '\\' | str replace -a "\t" '\t' | str replace -a "\n" '\n' | str replace -a "\r" '\r'
}

def fields [] {
  each {|f| $f | escape } | str join "\t"
}

# The line and column of a place in a file, counted in bytes from the file's start. Columns count characters from 1.
def position [file: string, at: int] {
  let before = open --raw $file | into binary | bytes at 0..<$at | decode utf-8 | split row "\n"
  {line: ($before | length), column: (($before | last | str length) + 1)}
}

# The @error_raised line for a parse error, from the text that `nu --error-style plain` writes, such as:
#
#   Error: nu::parser::unexpected_eof
#
#     x Unexpected end of code.
#      ,-[/path/main.nu:3:17]
#
# `main` is the path of main.nu, and `spans` are the spans that `nu --ide-check` gives, which add where the error ends.
export def parse-error-raised [main: string, text: string, spans: list] {
  let code = $text | parse -r 'Error: (?<code>\S+)' | get code.0? | default ""
  let message = $text | parse -r '(?m)^\s*x (?<m>.*)$' | get m.0? | default ""
  let place = $text | parse -r ',-\[(?<file>.*):(?<line>\d+):(?<column>\d+)\]' | get 0?
  let name = $code | str replace 'nu::parser::' ''
  let kind = if $name in $SYNTAX_CODES { "syntax" } else { "compile" }
  if $place == null {
    return ([@error_raised $kind "" $code $message raw $text] | fields)
  }
  let file = $place.file | path basename
  let line = if $file == "main.nu" { $place.line } else { "" }
  mut pairs = [file $file start_column $place.column]
  let span = $spans | where message == $message | get span.0?
  if $file == "main.nu" and $span != null {
    let end = position $main $span.end
    if $span.end > $span.start { $pairs = ($pairs | append [end_line $end.line end_column $end.column]) }
  }
  [@error_raised $kind $line $code $message ...$pairs] | fields
}

# Sends the events for an error caught at run time, writes Nushell's own error to stderr, and ends the program with exit code 1.
export def report [error: record] {
  (runtime-error-raised $error) + "\n" | save --append --raw $env.INTEROP_CALLS
  print --stderr --no-newline $error.rendered
  exit 1
}

# The events for an error caught at run time.
# An error can hold the error that caused it, in `inner`, down to the real error.
# A closure's error is held by the command that ran the closure, such as `each`.
# With NU_BACKTRACE=1, each call to a command also holds the error from inside that command, as a "chained_error".
def runtime-error-raised [error: record] {
  mut links = []
  mut link = $error.details
  while ($link.inner? | is-not-empty) {
    $links = ($links | append $link)
    $link = $link.inner.0
  }
  # The real error's own place, then each place that led to it, innermost first.
  # A frame's function is the command called at the frame outside it.
  let real = place-of $link
  let outer = $links | reverse | each {|l| place-of $l | insert call ($l.code? == "chained_error") }
  let places = [$real] | append $outer
  let frames = $places | enumerate | each {|p|
    let caller = $places | get -o ($p.index + 1)
    let function = if $caller != null and $caller.call? == true { $caller.word | split row " " | first } else { "" }
    {place: $p.item, function: $function}
  } | where place.file? != null
  let student = $frames | where place.file == "main.nu" | get 0?
  let line = $student.place.line? | default ""
  mut pairs = []
  if $student != null and $student.place == $real {
    $pairs = [file main.nu start_column $real.column end_line $real.end_line end_column $real.end_column]
  }
  # `error make` gives no code, and Nushell shows it as the general one.
  let code = $link.code? | default "nu::shell::error"
  let raised = [@error_raised runtime $line $code ($link.msg? | default "") ...$pairs] | fields
  let added = $frames | each {|f| [@error_frame_added $f.place.line $f.place.file $f.function] | fields }
  [$raised] | append $added | str join "\n"
}

# Where an error's first label points, with the text there, which for a call is the command's name.
# A place in a traced copy of main.nu is moved back to the same place in the student's own file.
def place-of [error: record] {
  let location = $error.labels?.0?.location?
  if $location == null or not ($location.file | path exists) { return {} }
  let map = $"($location.file).inserts.nuon"
  let place = if ($map | path exists) {
    let traced = open $map
    {file: $traced.source, start: (untraced $traced.inserts $location.start), end: (untraced $traced.inserts $location.end)}
  } else {
    $location
  }
  let start = position $place.file $place.start
  let end = position $place.file $place.end
  let word = open --raw $place.file | into binary | bytes at ($place.start)..<($place.end) | decode utf-8
  {file: ($place.file | path basename), line: $start.line, column: $start.column, end_line: $end.line, end_column: $end.column, word: $word}
}

# The place in the student's file of a place in the traced copy, from the calls inserted before it.
def untraced [inserts: list, at: int] {
  mut shift = 0
  for insert in $inserts {
    let traced_at = $insert.at + $shift
    if $traced_at > $at { break }
    if $at < $traced_at + $insert.length { return $insert.at }
    $shift += $insert.length
  }
  $at - $shift
}
