# What a package reads through `closure-lib`, and what it receives as
# `lib` from the package set.
{ closure-lib, ... }:
{
  lib,
  writeText,
}:
writeText "lib-probe" ""
// {
  libHasCaisson = lib ? caisson;
  crates = builtins.attrNames closure-lib.caisson.sourceDirs.crates;
}
