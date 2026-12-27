# SPDX-License-Identifier: MIT
#
# A nixpkgs instantiation whose rules differ from those of the nixpkgs
# releases caisson is tested against: it builds a set for x86_64-darwin
# and refuses aarch64-darwin. The set records the system it is for and
# the libs its single stdenv stage received.
{
  localSystem,
  stdenvStages,
  ...
}:
let
  stages = stdenvStages {
    lib = { };
    inherit localSystem;
    crossSystem = localSystem;
    config = { };
    overlays = [ ];
    crossOverlays = [ ];
  };
  stage = builtins.head stages { };
in
if localSystem.system == "aarch64-darwin" then
  throw "The stub nixpkgs does not support aarch64-darwin."
else
  {
    inherit (localSystem) system;
    stageLibIsComposed = stage.lib ? caisson-core;
    stdenvLibIsComposed = stage.stdenvLib ? caisson-core;
  }
