def inner [] { 1 / 0 }
def outer [] { inner }

let message = try { outer } catch {|error| $error.msg }
print $message
[1 2] | get 5
