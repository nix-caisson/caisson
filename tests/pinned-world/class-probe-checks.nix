# SPDX-License-Identifier: MIT
#
# The checks each configuration of the class-probe world records
# without the module `checks-probe` (tests/pinned-world/class-probe),
# by `<integration>.<name>`, for every configuration whose evaluation
# result has a system. The top configuration, which does not import the
# module, is left out.
{
  "caisson-disko.registered" = [ "format" ];
  "caisson-microvm.pool" = [ ];
  "disko.registered" = [ "format" ];
  "flake-parts.registered" = [ "default-package" ];
  "hjem.registered" = [ "manifest" ];
  "home-manager.minimal" = [ "activation" ];
  "home-manager.registered" = [ "activation" ];
  "kubenix.registered" = [ "result" ];
  "nemacs.registered" = [ "activation" ];
  "nix-topology.registered" = [ "output" ];
  "nix-unit.registered" = [ "unit" ];
  "nixidy.registered" = [ "environment" ];
  "nixos-test.registered" = [ "test" ];
  "nixos.alpha" = [ "toplevel" ];
  "nixos.beta" = [ "toplevel" ];
  "nixos.given-an-entry" = [ ];
  "nixos.guest" = [ "toplevel" ];
  "nixos.microvm-host" = [ "toplevel" ];
  "nixos.minimal" = [ ];
  "nixos.registered" = [ "toplevel" ];
  "nixos.upstream" = [ "runner" ];
  "nixvim.registered" = [ "activation" ];
  "nvf.registered" = [ "activation" ];
  "structural.registered" = [ ];
  "system-manager.registered" = [ "toplevel" ];
  "terranix.registered" = [ "json" ];
  "treefmt-nix.registered" = [ ];
}
