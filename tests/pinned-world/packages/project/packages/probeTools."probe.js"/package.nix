# A package under a segment the package set does not hold, with a dot
# in its name.
{ ... }:
{ topside, writeText }: writeText "probe-js" "" // { inherit topside; }
