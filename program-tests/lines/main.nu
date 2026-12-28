use maze.nu *

def walk [steps: int] {
  for i in 1..$steps {
    move
  }
  $steps * 2
}

let walked = (walk 2)
move; turn-left
mut total = 0
$total += $walked
let doubled = [1 2] | each {|n| $n * 2 }
print $"total ($total)"
