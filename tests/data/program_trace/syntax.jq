# Uses most of jq's syntax, so that a test can check the traced copy gives the same output. | A comment with a pipe.
def addall(f; $init):
  reduce f as $x ($init;
    . + $x);
def pairs: to_entries | map("\(.key)=\(.value | tostring)") | join(",");
[1, 2, 3] as [$a, $b]
| {a: $a,
   b: ($b
     | . * 10),
   c: "x\($a | . + 1)y"}
| pairs as $p
| [foreach range(4) as $i (0;
      . + $i;
      [$i, .])]
| . as $acc
| try error("boom") catch ("caught " + .)
| label $out | first(range(10) | if . > 2 then ., break $out elif . == 1 then "one" else empty end)
| [.[]?] as [$q] ?// $q
| {x: {y: 1}} | .x.y |= . + 1 | .x.z = 5
| path(.x | .y)
| [limit(2; repeat(1))]
| @base64 "v=\(.)"
| addall(range(3); 0)
| [$p, $acc, $__loc__.line, .,
  (1,
   2 | . * 2),
  {if: 1,
   then: (2
     | . + 1)}]
