# SPDX-License-Identifier: MIT
#
# The flake-parts top configuration of the nix-unit test, evaluated for
# x86_64-linux and aarch64-linux. It declares the nix-unit
# configurations `passing` and `failing`, which take the modules
# registered under their names (configs/nix-unit).
{ ... }:
{ lib, ... }:
{
  systems = [
    "x86_64-linux"
    "aarch64-linux"
  ];
  caisson.children.nix-unit = lib.caisson.nix-unit.mkConfigurations { };
}
