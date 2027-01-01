# SPDX-License-Identifier: MIT
#
# The flake-parts top configuration whose library has no root and registers
# an eval data directory and source directories below a store path,
# evaluated for x86_64-linux. It declares the nix-unit configuration
# `sandbox-paths` (configs/nix-unit).
{ ... }:
{ lib, ... }:
{
  systems = [ "x86_64-linux" ];
  caisson.children.nix-unit = lib.caisson.nix-unit.mkConfigurations { };
}
