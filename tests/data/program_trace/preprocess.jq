# jq gives a function no way to learn the line it was called from.
# So the test runner's build runs this over main.jq, as
#   jq --raw-input --slurp --raw-output -L <folder> --from-file preprocess.jq main.jq > the file it will run
# Each of a world's functions has a twin that takes the line, such as move_at($line),
# and this rewrites move on line 7 into move_at(7). Every line keeps its number.

def name: "[A-Za-z_][A-Za-z0-9_]*";

# Splits the code into pieces that join back into the same text.
def pieces:
  [match("\\\\[\\s\\S]|[.$@]?\(name)(?:::\(name))*|[\\s\\S]"; "g").string];

# Gives each piece the line it is on, and says whether it is code.
# A string can hold code, as in "\(move)", so the modes are kept on a stack.
def marked:
  reduce pieces[] as $piece ({stack: ["code"], comment: false, line: 1, out: []};
    (.stack[-1] == "code" and (.comment | not)) as $code
    | .out += [{text: $piece, line, code: ($code and $piece != "\"" and $piece != "#")}]
    | if $piece == "\n" then .line += 1 | .comment = false
      elif .comment then .
      elif .stack[-1] == "string" then
        if $piece == "\"" then .stack |= .[:-1]
        elif $piece == "\\(" then .stack += ["code"]
        else .
        end
      elif $piece == "\"" then .stack += ["string"]
      elif $piece == "#" then .comment = true
      elif $piece == "(" then .stack += ["code"]
      elif $piece == ")" and (.stack | length) > 1 then .stack |= .[:-1]
      else .
      end)
  | .out;

# The functions of the modules that the program includes or imports, with the prefix the program gives them.
# A function has a twin when its module defines <name>_at with one more argument.
def twins:
  [ match("(?:^|\\n|;)\\s*(?:include\\s+\"([^\"]+)\"|import\\s+\"([^\"]+)\"\\s+as\\s+(\(name)))"; "g").captures
    | map(.string) as [$included, $imported, $alias]
    | (if $included then "" else "\($alias)::" end) as $prefix
    | (try ($included // $imported | modulemeta.defs) catch []) as $defs
    | $defs[]
    | capture("^(?<name>.+)_at/(?<arity>\\d+)$")
    | "\(.name)/\((.arity | tonumber) - 1)" as $plain
    | select($defs | index($plain))
    | {key: "\($prefix)\($plain)", value: true}
  ] | from_entries;

# The names the program defines itself, as functions or as a function's arguments.
# A call to one of them is the program's own, so it is left alone.
def own($marked):
  [$marked[] | select(.code and (.text | test("^\\s+$") | not)) | .text] as $code
  | reduce range($code | length) as $i ({names: {}, head: false};
      $code[$i] as $piece
      | if $piece == "def" then .names[$code[$i + 1] // ""] = true | .head = true
        elif .head and ($piece == ":" or $piece == ")") then .head = false
        elif .head and ($piece | test("^\(name)$")) then .names[$piece] = true
        else .
        end)
  | .names;

twins as $twins
| marked as $marked
| own($marked) as $own
| [range($marked | length) as $i | $marked[$i] | select(.code and (.text | test("^\\s+$") | not)) | . + {index: $i}] as $code
| reduce range($code | length) as $i ($marked;
    $code[$i] as $piece
    | ($code[$i + 1].text // "") as $next
    | if $i > 0 and $code[$i - 1].text == "def" then .
      elif $next == ":" or $own[$piece.text] then .
      elif $next == "(" and ([$twins | keys[] | select(startswith("\($piece.text)/") and (endswith("/0") | not))] | length) > 0 then
        .[$piece.index].text = "\($piece.text)_at"
        | .[$code[$i + 1].index].text = "(\($piece.line); "
      elif $next != "(" and $twins["\($piece.text)/0"] then
        .[$piece.index].text = "\($piece.text)_at(\($piece.line))"
      else .
      end)
| map(.text) | join("")
