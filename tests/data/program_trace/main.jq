include "maze";

def walk($n):
  if $n == 0 then .
  else move
  | walk($n - 1)
  end;

"Setting off" | debug
| walk(2) as $steps
| turn_left
| reduce range(3) as $i (0;
    . + $i)
| if can_move then move else . end
| empty
