# Include this file to call the world's functions.
# A function that does something gives back its input, so calls join with a pipe: move | turn_left.
# A function that asks a question gives true or false.
# Each function has a twin that ends in "_at" and takes the line of the call.
# The build writes the twin in place of each call in your code, so every call carries its line.

import "interop" as Interop;

def move_at($line): Interop::exec("move"; $line; []) as $reply | .;

# Moves the character one cell forward.
def move: move_at(0);

def turn_left_at($line): Interop::exec("turn_left"; $line; []) as $reply | .;

# Turns the character 90 degrees to its left.
def turn_left: turn_left_at(0);

def turn_right_at($line): Interop::exec("turn_right"; $line; []) as $reply | .;

# Turns the character 90 degrees to its right.
def turn_right: turn_right_at(0);

def can_move_at($line): Interop::exec("can_move"; $line; []) == "true";

# Says whether the cell ahead of the character is free.
def can_move: can_move_at(0);

def can_turn_left_at($line): Interop::exec("can_turn_left"; $line; []) == "true";

# Says whether the cell to the character's left is free.
def can_turn_left: can_turn_left_at(0);

def can_turn_right_at($line): Interop::exec("can_turn_right"; $line; []) == "true";

# Says whether the cell to the character's right is free.
def can_turn_right: can_turn_right_at(0);
