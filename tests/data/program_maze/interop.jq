# A jq program can't open a file, so it can't open the engine's two pipes.
# The test runner's bin/run-program.sh connects them to the program:
# a line that the program writes to stderr after the character "\u001e" goes to the calls pipe,
# and the replies pipe is the program's input, read one line at a time with `input`.

# Sends one call with the line of the program that made it, and gives the reply's value as a string.
# $args is an array of the arguments.
# It stops the program if the engine replies with an error, or says the scenario is complete.
# `halt` and `halt_error` can't be caught with `try`.
def exec($name; $line; $args):
  ([$name, $line] + $args | map(tostring) | "\u001e\(join("\t"))\n" | stderr) as $sent
  | (try input catch "error") as $reply
  | ($reply | index("\t")) as $tab
  | (if $tab then $reply[:$tab] else $reply end) as $status
  | if $status == "done" then halt
    elif $status != "ok" then "" | halt_error(1)
    elif $tab then $reply[$tab + 1:]
    else ""
    end;
