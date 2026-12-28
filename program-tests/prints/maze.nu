use interop.nu

export-env {
  interop exec program_started 0
}

# Nushell gives a missing optional argument the place of the call.
# So each function takes an `at` that a program leaves out, and reads the call's place from it.

# Moves the character one cell forward.
export def move [at?: nothing]: nothing -> nothing {
  interop exec move (metadata $at).span.start | ignore
}

# Turns the character 90 degrees to its left.
export def turn-left [at?: nothing]: nothing -> nothing {
  interop exec turn_left (metadata $at).span.start | ignore
}

# Turns the character 90 degrees to its right.
export def turn-right [at?: nothing]: nothing -> nothing {
  interop exec turn_right (metadata $at).span.start | ignore
}

# Says whether the cell ahead of the character is free.
export def can-move [at?: nothing]: nothing -> bool {
  (interop exec can_move (metadata $at).span.start) == "true"
}

# Says whether the cell to the character's left is free.
export def can-turn-left [at?: nothing]: nothing -> bool {
  (interop exec can_turn_left (metadata $at).span.start) == "true"
}

# Says whether the cell to the character's right is free.
export def can-turn-right [at?: nothing]: nothing -> bool {
  (interop exec can_turn_right (metadata $at).span.start) == "true"
}
