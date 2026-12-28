# Rewrites a program so that it reports each line as it starts and each variable as it is bound.
# bin/build-program.sh runs it over the program that preprocess.jq wrote, as
#   jq --raw-input --slurp --raw-output --from-file trace.jq main.jq > traced.jq
# Every line keeps its number, so jq's own messages still name the student's lines.
#
# On line 4, `| move` becomes `| __wl(4) | move`.
# `walk(2) as $steps` on line 3, followed by `| turn_left` on line 4,
# becomes `walk(2) as $steps | __wv(3; "steps"; $steps) | __wl(4) | turn_left`.
# worlds_trace.jq defines both functions, and each passes its input through unchanged.

def name: "[A-Za-z_][A-Za-z0-9_]*";

# Splits the code into pieces that join back into the same text, as preprocess.jq does.
def pieces: [match("\\\\[\\s\\S]|[.$@]?\(name)(?:::\(name))*|[\\s\\S]"; "g").string];

# Gives each piece the line it is on, and says whether it is code.
def marked:
  reduce pieces[] as $piece ({stack: ["code"], comment: false, line: 1, out: []};
    (.stack[-1] == "code" and (.comment | not)) as $code
    | .out += [{text: $piece, line, code: ($code and $piece != "#")}]
    | if $piece == "\n" then .line += 1 | .comment = false
      elif .comment then .
      elif .stack[-1] == "string" then
        if $piece == "\"" then .stack |= .[:-1] | .out[-1].code = true
        elif $piece == "\\(" then .stack += ["code"] | .out[-1].code = true
        else .
        end
      elif $piece == "\"" then .stack += ["string"]
      elif $piece == "#" then .comment = true
      elif $piece == "(" then .stack += ["code"]
      elif $piece == ")" and (.stack | length) > 1 then .stack |= .[:-1]
      else .
      end)
  | .out;

# jq lets a keyword name an object's key, as in `{if: 1}`.
def keyword: IN("def", "if", "then", "elif", "else", "end", "as", "reduce", "foreach", "try", "catch", "label");

def opener: . == "(" or . == "[" or . == "{" or . == "\\(" or . == "if";
def closer: . == ")" or . == "]" or . == "}" or . == "end";

# Where the operand of a comma ends, as an index into $c, the code pieces.
# A comma binds tighter than a pipe, so `move,\nturn_left | x` can't take `__wl(2) |` after the comma.
# It takes brackets instead: `move,\n(__wl(2) | turn_left) | x`.
# Gives null when the operand holds a binding or a definition, because those reach past the next pipe.
def operand_end($c; $k):
  def scan($j; $depth; $tries; $loop):
    if $j >= ($c | length) then $j
    else
      $c[$j].text as $t
      | if ($t | keyword) and $c[$j + 1].text == ":" then scan($j + 1; $depth; $tries; $loop)
        elif $depth == 0 and $tries == 0 and $t == "catch" then $j
        elif $depth == 0 and ($t == "," or ($t == "|" and $c[$j + 1].text != "=") or $t == ";"
            or $t == "then" or $t == "elif" or $t == "else" or ($t | closer)) then $j
        elif $t == "as" and ($loop | not) then null
        elif $t == "def" or $t == "label" then null
        elif $t | opener then scan($j + 1; $depth + 1; $tries; $loop)
        elif $t | closer then scan($j + 1; $depth - 1; $tries; $loop)
        elif $depth == 0 and $t == "try" then scan($j + 1; $depth; $tries + 1; $loop)
        elif $depth == 0 and $t == "catch" then scan($j + 1; $depth; $tries - 1; $loop)
        elif $t == "reduce" or $t == "foreach" then scan($j + 1; $depth; $tries; true)
        elif $t == "as" then scan($j + 1; $depth; $tries; false)
        else scan($j + 1; $depth; $tries; $loop)
        end
    end;
  scan($k + 1; 0; 0; false);

def report($line; $vars): [$vars | unique[] as $v | "__wv(\($line); \"\($v)\"; $\($v)) | "] | join("");
def started($line): "__wl(\($line)) | ";

marked as $m
| [range($m | length) as $i | $m[$i] | select(.code and (.text | test("^\\s+$") | not)) | . + {i: $i}] as $c
# The first piece after the module directives.
| ([range($c | length) as $k | select($c[$k].text == ";" and
     ([$c[:$k][] | .text] | index("def") | not) and
     ([$c[:$k][] | .text] | any(. == "include" or . == "import"))) | $k + 1] | max // 0) as $start
| reduce range($start; $c | length) as $k ({ins: {}, defhead: false, pat: null, loops: [], openers: [], ifs: []};
    $c[$k] as $t
    | ($c[$k + 1] // {text: "", line: 0, i: ($m | length)}) as $n
    | (if $k == $start and $t.text != "def" then .ins[$t.i | tostring] += started($t.line) else . end)
    | if ($t.text | keyword) and $n.text == ":" and (.defhead | not) then .
      elif $t.text == "def" then .defhead = true | .vars = []
      elif .defhead and ($t.text | startswith("$")) then .vars += [$t.text[1:]]
      elif .defhead and $t.text == ":" then
        .defhead = false
        | .ins[$n.i | tostring] += report($t.line; .vars) + started($n.line)
      elif .defhead then .
      elif $t.text == "as" then .pat = {vars: [], depth: 0, line: $t.line}
      elif .pat != null then
        if ($t.text | test("^\\$\(name)$")) and $t.text != "$__loc__" then .pat.vars += [$t.text[1:]]
        elif $t.text == "[" or $t.text == "{" then .pat.depth += 1
        elif $t.text == "]" or $t.text == "}" then .pat.depth -= 1
        elif .pat.depth == 0 and $t.text == "|" then
          .ins[$n.i | tostring] += report(.pat.line; .pat.vars) + started($n.line)
          | .pat = null
        elif .pat.depth == 0 and $t.text == "(" then
          # The variables of a reduce or a foreach are reported at the start of each update.
          .loops += [{vars: .pat.vars, line: .pat.line, depth: (.openers | length)}]
          | .pat = null
          | .openers += ["("]
          | .ins[$n.i | tostring] += started($n.line)
        else .
        end
      elif $t.text | opener then
        .openers += [$t.text]
        | if $t.text == "if" then .ifs += [$t.line] else . end
        | if $t.text != "{" and $t.text != "if" and $n.line > $t.line then .ins[$n.i | tostring] += started($n.line) else . end
      elif $t.text | closer then
        .openers |= .[:-1]
        | if $t.text == "end" then .ifs |= .[:-1] else . end
        | if (.loops | length) > 0 and .loops[-1].depth == (.openers | length) then .loops |= .[:-1] else . end
      elif $t.text == ";" and (.loops | length) > 0 and .loops[-1].depth == (.openers | length) - 1 and (.loops[-1].done | not) then
        .loops[-1].done = true
        | .ins[$n.i | tostring] += report(.loops[-1].line; .loops[-1].vars) + started($n.line)
      elif $t.text == "," and .openers[-1] != "{" and $n.line > $t.line then
        operand_end($c; $k) as $end
        | if $end == null or $end == $k + 1 then .
          else
            .ins[$n.i | tostring] += "(" + started($n.line)
            | .ins[$c[$end - 1].i + 1 | tostring] += ")"
          end
      # A branch on the line of its `if` needs no marker of its own.
      elif ($t.text == "then" or $t.text == "else") and $n.line == .ifs[-1] then .
      elif (($t.text == "|" and $n.text != "=") or $t.text == "then" or $t.text == "else" or $t.text == ";")
          and $n.text != "def" and $n.text != "" then
        .ins[$n.i | tostring] += started($n.line)
      else .
      end)
| .ins as $ins
| [range($m | length) as $i | ($ins[$i | tostring] // "") + $m[$i].text] | join("")
| "include \"worlds_trace\"; " + .
