# Replaces Nushell's `print`, so that each print reaches the caller as @stdout_written with its line in main.nu.

alias core-print = print

def escape [] {
  str replace -a '\' '\\' | str replace -a "\t" '\t' | str replace -a "\n" '\n' | str replace -a "\r" '\r'
}

# The line in main.nu of a place counted in bytes across every file Nushell has read, or nothing for a place in another file.
def line-of [at: int] {
  let file = view files | where start <= $at and end > $at | get 0?
  if $file == null or ($file.filename | path basename) != "main.nu" { return "" }
  open --raw $file.filename | into binary | bytes at 0..<($at - $file.start) | decode utf-8 | split row "\n" | length
}

# Writes a value as the built-in `print` does: a string as it is, nothing as nothing, and anything else as a table.
def render [end: string] {
  let value = $in
  match ($value | describe) {
    "string" => ($value + $end)
    "nothing" => ""
    _ => (($value | table | into string | str replace -r '\n$' '') + $end)
  }
}

# Nushell gives the rest argument the place of the call, even when it is empty, so each print knows its line.
export def print [--no-newline (-n), --stderr (-e), --raw (-r), ...rest: any] {
  let input = $in
  if $stderr or ($env.INTEROP_CALLS? | is-empty) {
    if ($rest | is-empty) { $input | core-print --no-newline=$no_newline --stderr=$stderr --raw=$raw } else {
      core-print --no-newline=$no_newline --stderr=$stderr --raw=$raw ...$rest
    }
    return
  }
  let parts = if ($rest | is-empty) { [$input] } else { $rest }
  let end = if $no_newline { "" } else { "\n" }
  let text = $parts | each {|p| $p | render $end } | str join ""
  if $text == "" { return }
  $"@stdout_written\t(line-of (metadata $rest).span.start)\t($text | escape)\n" | save --append --raw $env.INTEROP_CALLS
}
