# SPDX-License-Identifier: MIT
#
# The top configuration of the registered world of the pinned-world suite.
# The composition of that world is named `pinned-world`, so
# `structural.mkTopConfiguration { }` evaluates this file. The file
# declares a configuration named `registered` in the integrations below, such
# as `caisson.children.nixos.registered`. None of them is given a
# module, so each takes the module registered for its integration under
# its attribute name, such as `configs/nixos/registered`. The NixOS configuration `minimal` of the nixos-minimal
# integration takes `configs/nixos-minimal/minimal`. The NixOS
# configuration `given-an-entry` is given that entry as its module, the
# way configurations that share a registered module take it.
{ ... }:
{ lib, ... }:
{
  caisson.children.nixos.registered = lib.caisson.nixos.mkConfiguration { };
  caisson.children.nixos.minimal = lib.caisson.nixos-minimal.mkConfiguration { };
  caisson.children.nixos.given-an-entry = lib.caisson.nixos-minimal.mkConfiguration {
    configModule = lib.caisson.configs.nixos-minimal.minimal;
  };
  caisson.children.home-manager.registered = lib.caisson.home-manager.mkConfiguration { };
  caisson.children.hjem.registered = lib.caisson.hjem.mkConfiguration { };
  caisson.children.structural.registered = lib.caisson.structural.mkConfiguration { };
  caisson.children.flake-parts.registered = lib.caisson.flake-parts.mkConfiguration { };
  caisson.children.caisson-colmena.registered = lib.caisson.caisson-colmena.mkConfiguration { };
  caisson.children.caisson-disko.registered = lib.caisson.caisson-disko.mkConfiguration { };
  caisson.children.disko.registered = lib.caisson.disko.mkConfiguration { };
  caisson.children.caisson-facter.registered = lib.caisson.caisson-facter.mkConfiguration { };
  caisson.children.terranix.registered = lib.caisson.terranix.mkConfiguration { };
  caisson.children.system-manager.registered = lib.caisson.system-manager.mkConfiguration { };
  caisson.children.treefmt-nix.registered = lib.caisson.treefmt-nix.mkConfiguration { };
  caisson.children.nvf.registered = lib.caisson.nvf.mkConfiguration { };
  caisson.children.nixvim.registered = lib.caisson.nixvim.mkConfiguration { };
  caisson.children.nemacs.registered = lib.caisson.nemacs.mkConfiguration { };
  caisson.children.nix-topology.registered = lib.caisson.nix-topology.mkConfiguration { };
  caisson.children.kubenix.registered = lib.caisson.kubenix.mkConfiguration { };
  caisson.children.nixidy.registered = lib.caisson.nixidy.mkConfiguration { };
  caisson.children.nixos-test.registered = lib.caisson.nixos-test.mkConfiguration { };
}
