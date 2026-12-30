# What the `lib` a package receives holds.
{ lib, writeText }:
writeText "lib-probe" ""
// {
  hasCaisson = lib ? caisson;
  crates = builtins.attrNames lib.caisson.sourceDirs.crates;
}
