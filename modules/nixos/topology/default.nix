# SPDX-License-Identifier: MIT
#
# A NixOS module for a NixOS configuration that a topology configuration
# reads: a NixOS configuration declared inside it. It imports the NixOS
# module of nix-topology from the nix-topology source the topology
# configuration resolved, read through
# `lib.caisson-core.evalManifest.nearest.topology`. That module declares
# the `topology` options of the NixOS configuration, which nix-topology
# reads.
#
# The default module of the topology class adds this module to the
# nearest NixOS configurations declared inside a topology configuration.
# A NixOS configuration that passes `moduleImports` selects its modules
# itself, and then it lists this module itself, as `caisson/topology` in
# a flake that lists caisson in `projects`.
{ ... }:
{ lib, ... }:
let
  topologyConfiguration =
    lib.caisson-core.evalManifest.nearest.topology or (throw ''
      caisson's `topology` NixOS module imports the NixOS module of nix-topology
      from the source of the topology configuration it is declared inside, and
      this NixOS configuration is not declared inside a topology configuration.
    '');
in
{
  _file = "caisson:topology";

  imports = [ "${topologyConfiguration.outputs.ecosystemSrc}/nixos/module.nix" ];
}
