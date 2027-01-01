# SPDX-License-Identifier: MIT
#
# The flake-parts top configuration of the input cycle of the nix-unit test,
# evaluated for x86_64-linux. It declares the nix-unit configuration
# `input-cycle` (configs/nix-unit).
{ ... }:
{ lib, ... }:
{
  systems = [ "x86_64-linux" ];
  caisson.children.nix-unit = lib.caisson.nix-unit.mkConfigurations { };
}
