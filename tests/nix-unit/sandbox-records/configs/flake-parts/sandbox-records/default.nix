# SPDX-License-Identifier: MIT
#
# The flake-parts caisson top whose library has pinned dependencies, a
# root, and a declared default updater, evaluated for x86_64-linux. It
# declares the nix-unit configuration `sandbox-records` (configs/nix-unit).
{ ... }:
{ lib, ... }:
{
  systems = [ "x86_64-linux" ];
  caisson.nix-unit.configurations = lib.caisson.nix-unit.mkConfigurations { };
}
