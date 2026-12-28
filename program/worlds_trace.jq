# The traced copy of main.jq includes this file. Each function writes one event to stderr
# after the character U+001E, as interop.jq does with each call, and passes its input through.
# program/relay.awk sends the events on to the caller.

# Line 4 is about to run.
def __wl($line): ("\u001e@line_started\t\($line)\n" | stderr) as $_ | .;

# Line 3 bound $name to $value. The value is shown as JSON, cut to 200 characters.
def __wv($line; $name; $value):
  ($value | tojson | if length > 200 then .[:200] + "…" else . end
   | gsub("\\\\"; "\\\\")) as $text
  | ("\u001e@variable_changed\t\($line)\t\($name)\t\($text)\n" | stderr) as $_ | .;
