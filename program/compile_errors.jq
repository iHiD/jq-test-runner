# Turns jq's compile errors into @error_raised events, one per line of output.
# bin/build-program.sh runs it over what jq printed, as
#   jq --raw-input --slurp --raw-output --arg dir <program-dir> --from-file compile_errors.jq errors.txt
#
# jq prints each error as a header, the code it is in, and carets under the part it means:
#   jq: error: syntax error, unexpected '|' at <top-level>, line 3, column 1:
#       | "three"
#       ^
# <top-level> is the file that jq was given, which is main.jq.
# After a syntax error, jq's other errors follow from it, so only the first syntax error is sent.

def escape: gsub("\\\\"; "\\\\") | gsub("\t"; "\\t") | gsub("\n"; "\\n") | gsub("\r"; "\\r");

def file: if . == "<top-level>" then "main.jq" else ltrimstr($dir + "/") end;

def event:
  sub("\\s+$"; "") as $raw
  | ($raw | split("\n")) as $lines
  | ($lines[0] | ltrimstr("jq: error: ")) as $header
  | ($header | capture("^(?<message>.*) at (?<file>.+), line (?<line>\\d+), column (?<column>\\d+):$") // {message: $header}) as $at
  | ($lines[1:] | map(select(test("^\\s*\\^+\\s*$")))) as $carets
  | {
      kind: (if $at.message | startswith("syntax error") then "syntax" else "compile" end),
      line: ($at.line // ""),
      message: $at.message,
      pairs: (
        (if $at.file then ["file", ($at.file | file)] else [] end)
        + (if $at.column then ["start_column", $at.column] else [] end)
        + (if $at.column and ($lines | length) == 3 and ($carets | length) == 1
           then ["end_column", ($at.column | tonumber) + ($carets[0] | gsub("[^^]"; "") | length) - 1 | tostring]
           else [] end)
        + ["raw", $raw])
    };

[split("\n") | map(select(test("^jq: \\d+ compile errors?$") | not)) | join("\n")
 | splits("(?m)^(?=jq: error: )") | select(test("^jq: error: "))
 | event]
| (map(select(.kind == "syntax")) | first // null) as $syntax
| (if $syntax then [$syntax] else . end)[]
| ["@error_raised", .kind, .line, "", .message] + .pairs
| map(escape) | join("\t")
