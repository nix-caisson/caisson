# SPDX-License-Identifier: MIT
#
# The caisson top of the registered world of the pinned-world suite.
# The composition of that world is named `pinned-world`, so
# `structural.mkTopConfiguration { }` evaluates this file. The file
# declares a configuration named `registered` in the integrations below, such
# as `caisson.nixos.configurations.registered`. None of them is given a
# module, so each takes the module registered for its integration under
# its attribute name, such as `configs/nixos/registered`. The NixOS configuration `minimal` of the nixos-minimal
# integration takes `configs/nixos-minimal/minimal`. The NixOS
# configuration `given-an-entry` is given that entry as its module, the
# way configurations that share a registered module take it.
{ ... }:
{ lib, ... }:
{
  caisson.nixos.configurations.registered = lib.caisson.nixos.mkConfiguration { };
  caisson.nixos.configurations.minimal = lib.caisson.nixos-minimal.mkConfiguration { };
  caisson.nixos.configurations.given-an-entry = lib.caisson.nixos-minimal.mkConfiguration {
    configModule = lib.caisson.configs.nixos-minimal.minimal;
  };
  caisson.home-manager.configurations.registered = lib.caisson.home-manager.mkConfiguration { };
  caisson.hjem.configurations.registered = lib.caisson.hjem.mkConfiguration { };
  caisson.structural.configurations.registered = lib.caisson.structural.mkConfiguration { };
  caisson.flake-parts.configurations.registered = lib.caisson.flake-parts.mkConfiguration { };
  caisson.caisson-colmena.configurations.registered = lib.caisson.caisson-colmena.mkConfiguration { };
  caisson.caisson-disko.configurations.registered = lib.caisson.caisson-disko.mkConfiguration { };
  caisson.disko.configurations.registered = lib.caisson.disko.mkConfiguration { };
  caisson.caisson-facter.configurations.registered = lib.caisson.caisson-facter.mkConfiguration { };
  caisson.terranix.configurations.registered = lib.caisson.terranix.mkConfiguration { };
  caisson.system-manager.configurations.registered = lib.caisson.system-manager.mkConfiguration { };
  caisson.treefmt-nix.configurations.registered = lib.caisson.treefmt-nix.mkConfiguration { };
  caisson.nvf.configurations.registered = lib.caisson.nvf.mkConfiguration { };
  caisson.nixvim.configurations.registered = lib.caisson.nixvim.mkConfiguration { };
  caisson.nemacs.configurations.registered = lib.caisson.nemacs.mkConfiguration { };
  caisson.nix-topology.configurations.registered = lib.caisson.nix-topology.mkConfiguration { };
  caisson.kubenix.configurations.registered = lib.caisson.kubenix.mkConfiguration { };
  caisson.nixidy.configurations.registered = lib.caisson.nixidy.mkConfiguration { };
  caisson.nixos-test.configurations.registered = lib.caisson.nixos-test.mkConfiguration { };
}
