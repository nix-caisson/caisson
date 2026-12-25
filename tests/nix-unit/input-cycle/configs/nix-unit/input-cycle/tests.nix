# SPDX-License-Identifier: MIT
#
# Cases over the dependency `cycle`, the flake `a`, whose input `b` has
# `a` as its input, as the build sandbox evaluates them again.
{ dependencies, ... }:
let
  a = dependencies.cycle;
in
{
  testTheFlakeReadsItsInput = {
    expr = a.inputName;
    expected = "b";
  };
  testTheInputReadsTheFlake = {
    expr = a.inputs.b.inputName;
    expected = "a";
  };
  testTheCycleLeadsBackToTheFlake = {
    expr = a.inputs.b.inputs.a.outPath == a.outPath;
    expected = true;
  };
}
