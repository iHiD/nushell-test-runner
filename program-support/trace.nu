# Rewrites main.nu so that it reports each statement before it runs, and each variable it sets.
# Every insertion goes on its statement's own line, so no line moves.
# The commands it inserts, `__wl` and `__wv`, are in worlds_trace.nu.
#
# Usage: nu -n trace.nu main.nu traced/main.nu
#
# For example, line 3 `let x = (double 2)` becomes `__wl 3; let x = (double 2); __wv 3 "x" $x`.
# If main.nu doesn't parse, or the traced copy doesn't, it exits with 1.

# The traced copy is checked with the inserted commands in scope.
use worlds_trace.nu *

# Statements that run when the file is parsed, so they never start a line.
const PARSE_TIME = [use export "export def" "export use" def alias module const overlay extern]

# Statements that can't be piped into, so a block that starts with one gets `__wl <line>;`.
const NO_INPUT = [let mut for while loop return break continue if match try "error make"]

# Blocks that run once when their statement runs, so a statement on the same line as theirs is the same step.
const RUN_ONCE = [if match try]

def main [file: string, out: string] {
  # nu-check reads a relative path from this script's folder.
  if not (nu-check ($file | path expand)) { exit 1 }
  let src = open --raw $file
  let signatures = student-signatures $src
  let inserts = walk {src: $src, signatures: $signatures} $src 0 {statements: true}
    | sort-by at
  let bytes = $src | into binary
  mut parts = []
  mut from = 0
  for ins in $inserts {
    $parts = ($parts | append ($bytes | bytes at $from..<($ins.at)) | append ($ins.text | into binary))
    $from = $ins.at
  }
  $parts = ($parts | append ($bytes | bytes at $from..))
  $parts | bytes collect | save --force --raw $out
  # worlds_errors.nu reads this to give an error the student's own columns.
  {source: ($file | path expand), inserts: ($inserts | each {|i| {at: $i.at, length: ($i.text | str length -b)} })}
  | to nuon | save --force --raw $"($out).inserts.nuon"
  if not (nu-check ($out | path expand)) { exit 1 }
}

def line-of [src: string, at: int] {
  $src | into binary | bytes at 0..<$at | decode utf-8 | split row "\n" | length
}

# The `def` lines of the student's own commands.
# Each fragment is parsed with them in front, so a closure passed to one of the student's commands is still found.
def student-signatures [src: string] {
  ast ("null\n" + ($src | str replace -ra '\$in\b' '$$wi')) --json | get block | from json | get pipelines | skip 1
  | each {|p| $p.elements.0.expr }
  | where {|e| ($e.expr.Call?.head.span_source? | default "") in [def "export def"] }
  | each {|e|
    let args = $e.expr.Call.arguments | each {|a| $a.Positional?.span?.span_source? } | where $it != null
    let name = $args | where {|a| not ($a | str starts-with "[") and not ($a | str starts-with "{") } | first
    let sig = $args | where {|a| $a | str starts-with "[" } | first
    $"def ($name) ($sig) {}\n"
  }
  | prepend "let wi: any = null\n"
  | {text: ($in | str join ""), count: ($in | length)}
}

# Parses one fragment of the file and returns the insertions it needs.
# `base` is where the fragment starts in the file, in bytes.
# `ctx.statements` is false for an expression, such as a `let`'s value, whose own statements aren't reported.
# `ctx.prefix` goes in front of the first statement, `ctx.takes_input` says whether that statement receives the block's input,
# and `ctx.same_line` names the line of a statement whose block runs once, so its block's statements on that line are part of its step.
def walk [file: record, frag: string, base: int, ctx: record] {
  # Nushell wraps a whole block that uses `$in` into one expression, so `$in` is parsed as a variable of the same length.
  let plain = $frag | str replace -ra '\$in\b' '$$wi'
  let parsed = ast ($file.signatures.text + "null\n" + $plain) --json | get block | from json
  let marker = $parsed.pipelines | get $file.signatures.count
  let zero = $marker.elements.0.expr.span.start + 5
  let to_file = {|s| $s - $zero + $base }
  let own = $parsed.pipelines | skip ($file.signatures.count + 1)
  mut inserts = []
  mut first = true
  mut last_line = $ctx.same_line? | default 0
  for p in $own {
    let head_el = $p.elements.0.expr
    let start = do $to_file $head_el.span.start
    let line = line-of $file.src $start
    let call = $head_el.expr.Call?
    let external = $head_el.expr.ExternalCall? != null
    let head = if $call != null { $call.head.span_source } else if $external { $head_el.expr.ExternalCall.0.span.span_source } else { "" }
    let pre = if $first { $ctx.prefix? | default "" } else { "" }
    if ($ctx.statements and not ($head in $PARSE_TIME)) {
      # A statement on the same line as the one before it is part of the same step.
      let repeat = $line == $last_line
      $last_line = $line
      let pipe_in = $first and ($ctx.takes_input? | default false) and ($call != null or $external) and not ($head in $NO_INPUT)
      let text = if $repeat { $pre } else if $pipe_in { $"($pre)__wl ($line) | " } else { $"($pre)__wl ($line); " }
      if $text != "" { $inserts = ($inserts | append {at: $start, text: $text}) }
    } else if $pre != "" {
      $inserts = ($inserts | append {at: $start, text: $pre})
    }
    $first = false

    let end = do $to_file ($p.elements | last | get expr.span.end)
    if $call != null and $head in [let mut] {
      let name = $call.arguments.0.Positional.span.span_source
      $inserts = ($inserts | append {at: $end, text: $"; __wv ($line) ($name | to nuon) $($name)"})
    }
    let op = $head_el.expr.BinaryOp?
    let operator = if $op == null { null } else { $op.1.expr }
    if ($operator | describe -d | get type) == "record" and $operator.Operator?.Assignment? != null {
      let name = $op.0.span.span_source | str replace -r '^\$' '' | split row "." | first
      if $name != "env" {
        $inserts = ($inserts | append {at: $end, text: $"; __wv ($line) ($name | to nuon) $($name)"})
      }
    }

    for b in (blocks-in $p) {
      let b_start = do $to_file $b.span.start
      let found = if $head in [let mut] {
        walk $file $b.span.span_source $b_start {statements: false}
      } else {
        nested $file $b.span.span_source $b_start (line-of $file.src $b_start) $call $head ($b.expr.Closure? != null) $line
      }
      $inserts = ($inserts | append $found)
    }
  }
  $inserts
}

# Walks a nested block: strips its braces and closure parameters, and reports
# the parameters (and a `for` variable) at the start of the body.
def nested [file: record, text: string, start: int, line: int, call: any, head: string, closure: bool, parent_line: int] {
  if not ($text | str starts-with "{") {
    return (walk $file $text $start {statements: false})
  }
  let params = $text | parse -r '^\{\s*\|(?<p>[^|]*)\|' | get p.0? | default ""
  let skip = if $params == "" { 1 } else { ($text | parse -r '^(?<h>\{\s*\|[^|]*\|)' | get h.0 | str length -b) }
  let inner = $text | str substring -b $skip..<(($text | str length -b) - 1)
  mut names = $params | split row "," | each {|n| $n | str trim | split row ":" | first | str trim } | where $it != ""
  let is_def = $head in [def "export def"]
  if $is_def {
    let sig = $call.arguments | each {|a| $a.Positional?.span?.span_source? } | where {|t| $t != null and ($t | str starts-with "[") } | first
    # The text runs from `[` to the last `]`, after which come any input and output types.
    $names = ($sig | parse -r '^\[(?<p>[\s\S]*)\]' | get p.0
      | str replace -ra '#[^\n]*' ''
      | str replace -ra ':\s*[^\s,\]=]+(<[^>]*>)?' '' | str replace -ra '=\s*[^\s,\]]+' ''
      | split row -r '[,\s]+' | where {|n| $n != "" and not ($n | str starts-with "-") and not ($n | str starts-with "(") }
      | each {|n| $n | str replace -r '^\.\.\.' '' | str trim -c "?" })
  }
  if $head == "for" {
    $names = ($names | append $call.arguments.0.Positional.span.span_source)
  }
  # `_` is the name for a value that the code doesn't use.
  let prefix = $names | where $it != "_" | each {|n| $"__wv ($line) ($n | to nuon) $($n); " } | str join ""
  let same_line = if $head in $RUN_ONCE { $parent_line } else { null }
  walk $file $inner ($start + $skip) {statements: true, prefix: $prefix, takes_input: ($closure or $is_def), same_line: $same_line}
}

# Finds the Block and Closure expressions anywhere inside one pipeline, without going into them.
# A block is only its id in the parsed JSON, so every one in the pipeline's JSON text is one of its own.
# Searching the text is much faster than walking the parsed records.
def blocks-in [node: any] {
  $node | to json -r
  | parse -r '\{"expr":\{"(?<kind>Block|Closure)":(?<id>\d+)\},"span":\{"start":(?<start>\d+),"end":(?<end>\d+),"span_source":(?<source>"(?:[^"\\]|\\.)*")\}'
  | each {|b| {expr: (if $b.kind == "Block" { {Block: ($b.id | into int)} } else { {Closure: ($b.id | into int)} }), span: {start: ($b.start | into int), end: ($b.end | into int), span_source: ($b.source | from json)}} }
}
