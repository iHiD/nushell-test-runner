# `at` is where the student's call starts, counted in bytes across every file Nushell has read.
export def exec [name: string, at: int, ...args: any] {
  ([$name (line-of $at) ...$args] | str join "\t") + "\n" | save --append --raw $env.INTEROP_CALLS

  let reply = open --raw $env.INTEROP_REPLIES | lines | first | split row "\t"
  match $reply.0 {
    "ok" => ($reply.1? | default "")
    "done" => { exit 0 }
    _ => { exit 1 }
  }
}

def line-of [at: int] {
  let file = view files | where start <= $at and end > $at | get 0?
  if $file == null or ($file.filename | path basename) != "main.nu" {
    return 0
  }
  open --raw $file.filename
  | into binary
  | bytes at 0..<($at - $file.start)
  | decode utf-8
  | split row "\n"
  | length
}
