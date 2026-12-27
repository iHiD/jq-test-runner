include "maze";

"Setting off" | debug
| move
| turn_left
| if can_move then move else . end
| "Finished"
