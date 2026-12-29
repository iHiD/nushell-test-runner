use maze.nu *

def steps-per-turn [turns: int] {
  10 / $turns
}

def walk [turns: int] {
  move
  steps-per-turn $turns
}

walk 0
