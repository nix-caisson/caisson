# SPDX-License-Identifier: MIT
#
# A NixOS module for a NixOS configuration in the diagram of a nix-topology
# configuration, which is a NixOS configuration nested in the nix-topology
# configuration. It imports the NixOS
# module of nix-topology from the nix-topology source the nix-topology
# configuration resolved, read through
# `lib.caisson-core.evalManifest.nearest.nix-topology`. That module declares
# the `topology` options of the NixOS configuration, which nix-topology
# reads.
#
# The default module of the topology class adds this module to the
# nearest NixOS configurations nested in a nix-topology configuration.
# A NixOS configuration that passes `moduleImports` selects its modules
# itself, and then it lists this module itself, as `caisson/topology` in
# a flake that lists caisson in `projects`.
{ ... }:
{ lib, ... }:
let
  topologyConfiguration =
    lib.caisson-core.evalManifest.nearest.nix-topology or (throw ''
      caisson's `topology` NixOS module imports the NixOS module of nix-topology
      from the source of the nix-topology configuration above it, and
      this NixOS configuration is not nested in a nix-topology configuration.
    '');
in
{
  _file = "caisson:topology";

  imports = [ "${topologyConfiguration.outputs.ecosystemSrc}/nixos/module.nix" ];
}
