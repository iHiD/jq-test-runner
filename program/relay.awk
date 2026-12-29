# Reads what jq writes to stdout and stderr, and sends the program's calls and events to the caller.
# bin/run-program.sh runs it as
#   jq --unbuffered ... 2>&1 | mawk -W interactive -v calls=<calls pipe> -f relay.awk
#
# A line that holds the character U+001E carries a call or an event after it.
# Text before that character, and every other line, is something the program printed: an output,
# or a text from `debug` or `stderr`. The relay sends it as @stdout_written with the line that was
# running, and passes it on to stdout. jq's own error messages go to stderr.
# A text written with jq's `stderr` has no new line of its own, so it is followed by the next call or event.
#
# jq's runtime error names no line of the program, so the relay sends it as @error_raised
# with the line that was running, and passes it on to stderr too.
# At the end, the relay writes that line to line_file, for a timeout error.
#
# The program can run the same line many times, so after 10,000 lines the relay sends
# @lines_stopped and drops the line and variable events that follow.

BEGIN {
  marker = sprintf("%c", 30)
  limit = 10000
  lines = 0
  stopped = 0
  previous = ""
  line = ""
}

function escape(text) {
  gsub(/\\/, "\\\\", text)
  gsub(/\t/, "\\t", text)
  gsub(/\r/, "\\r", text)
  return text
}

# jq: error (at <unknown>): Cannot index number with string "b"
# jq: error (at <unknown>) (not a string): {"x":1}
function send_error(text,    message) {
  message = text
  sub(/^jq: error \(at [^)]*\)/, "", message)
  sub(/^ \(not a string\)/, "", message)
  sub(/^: /, "", message)
  print "@error_raised\truntime\t" line "\t\t" escape(message) "\traw\t" escape(text) > calls
  fflush(calls)
}

# end is "\\n" for a whole line, and empty for a text that the next event follows.
function printed(text, end) {
  print "@stdout_written\t" line "\t" escape(text) end > calls
  printf "%s%s", text, (end == "" ? "" : "\n")
  previous = ""
}

{
  at = index($0, marker)
  if (!at) {
    if ($0 ~ /^jq: error/) {
      if ($0 ~ /^jq: error \(at [^)]*\)/) send_error($0)
      print > "/dev/stderr"
    } else printed($0, "\\n")
    next
  }

  text = substr($0, 1, at - 1)
  if (text != "") printed(text, "")

  sent = substr($0, at + 1)
  if (sent ~ /^@line_started\t/) {
    line = substr(sent, 15)
    # jq marks every pipe stage, so one line can announce itself several times in a row.
    if (sent == previous) next
    previous = sent
    if (stopped) next
    if (++lines > limit) {
      stopped = 1
      print "@lines_stopped\t" substr(sent, 15) > calls
      next
    }
  } else {
    # A loop on one line announces the line again after each binding or call.
    previous = ""
    if (stopped && sent ~ /^@variable_changed\t/) next
  }

  print sent > calls
  # A call waits for its reply, so it must reach the caller now.
  if (sent !~ /^@/) fflush(calls)
}

END {
  fflush(calls)
  if (line_file != "") print line > line_file
}
