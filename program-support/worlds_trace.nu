# The commands that program-support/trace.nu inserts into main.nu.
# Each one writes an event to the calls pipe, as the world's calls do, so events and calls stay in order.

# The most lines a run reports. After that, `__wl` sends @lines_stopped once and then nothing.
const LINE_LIMIT = 10000

# A command's changes to $env don't leave a closure, so the count of lines is kept in Nushell's in-memory database.
export-env {
  stor create --table-name worlds_trace --columns {lines: int} | ignore
  stor insert --table-name worlds_trace --data-record {lines: 0} | ignore
}

def escape [] {
  str replace -a '\' '\\' | str replace -a "\t" '\t' | str replace -a "\n" '\n' | str replace -a "\r" '\r'
}

def send [text: string] {
  $text + "\n" | save --append --raw $env.INTEROP_CALLS
}

# Sends @line_started. It passes its input through, so it can go in front of the first command of a block that receives input.
export def --env __wl [line: int] {
  let input = $in
  if ($env.__WORLDS_LINES_STOPPED? != true) {
    let count = stor open | query db "UPDATE worlds_trace SET lines = lines + 1 RETURNING lines" | get 0.lines
    if $count <= $LINE_LIMIT {
      send $"@line_started\t($line)"
    } else {
      if $count == $LINE_LIMIT + 1 { send $"@lines_stopped\t($line)" }
      $env.__WORLDS_LINES_STOPPED = true
    }
  }
  $input
}

# Sends @variable_changed, with the value as Nushell would write it in code.
export def __wv [line: int, name: string, value: any] {
  if ($env.__WORLDS_LINES_STOPPED? == true) { return }
  let type = $value | describe
  let shown = if ($type | str starts-with "closure") {
    # `to nuon` raises an error on a closure unless it writes the closure's code.
    # The code is the traced copy's, so the calls trace.nu inserted are taken out.
    $value | to nuon --serialize | from nuon
    | str replace -ra '; __wv \d+ "[^"]*" \$\w+' '' | str replace -ra '__wv \d+ "[^"]*" \$\w+; ' '' | str replace -ra '__wl \d+(; | \| )' ''
    | to nuon
  } else if ($type =~ 'error') {
    # A caught error holds the error itself, which `to nuon` raises again.
    $value.msg
  } else {
    $value | to nuon
  }
  send $"@variable_changed\t($line)\t($name | escape)\t($shown | escape)"
}
