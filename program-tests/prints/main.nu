use maze.nu *

def greet [name: string] {
  print $"hello ($name)"
}

greet "maze"
move
print "a" "b"; print -n "no new line"
[1 2] | print
print -e "to stderr"
"tab\there" | print
