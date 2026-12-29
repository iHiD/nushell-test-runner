# Checks that main.nu parses. If it doesn't, this prints its @error_raised line, writes Nushell's own error to stderr, and exits with 1.
#
# Usage: nu -n check.nu, in the program's folder

use worlds_errors.nu

def main [] {
  # nu-check reads a relative path from this script's folder.
  let main = $env.PWD | path join main.nu
  if (nu-check $main) { return }
  # Nushell parses the whole file before it runs anything, so neither command runs any of the program.
  let report = ^$nu.current-exe -n --error-style plain main.nu | complete
  let spans = ^$nu.current-exe -n --ide-check 10 main.nu | lines | each {|l| $l | from json }
    | where {|d| $d.type == "diagnostic" and $d.severity == "Error" }
  print (worlds_errors parse-error-raised $main $report.stderr $spans)
  print -e -n $report.stderr
  exit 1
}
