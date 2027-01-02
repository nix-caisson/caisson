# SPDX-License-Identifier: MIT
#
# The flake-parts top configuration whose library has pinned dependencies, a
# root, and a declared default updater, evaluated for x86_64-linux. It
# declares the nix-unit configuration `sandbox-records` (configs/nix-unit).
{ ... }:
{ lib, ... }:
{
  systems = [ "x86_64-linux" ];
  caisson.children.nix-unit = lib.caisson.nix-unit.mkConfigurations { };
}
