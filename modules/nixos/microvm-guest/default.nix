# SPDX-License-Identifier: MIT
#
# A NixOS module for a guest of a caisson-microvm configuration. The
# guest is a NixOS configuration nested in the caisson-microvm
# configuration. The module imports microvm.nix's
# guest module from the microvm.nix source the caisson-microvm
# configuration resolved, taken through
# `lib.caisson-core.evalManifest.nearest.caisson-microvm`. The guest
# sets its `microvm.*` options in the modules of the guest.
#
# The default module of the caisson-microvm class adds this module to
# the nearest NixOS configurations nested in a caisson-microvm
# configuration. A guest that passes `moduleImports` selects its
# modules itself, and then it lists this module itself.
{ ... }:
{ lib, ... }:
let
  microvmConfiguration =
    lib.caisson-core.evalManifest.nearest.caisson-microvm or (throw ''
      caisson's `microvm-guest` NixOS module imports microvm.nix's guest module from
      the source of the caisson-microvm configuration above it, and
      this NixOS configuration is not nested in a caisson-microvm
      configuration.
    '');
in
{
  _file = "caisson:microvm-guest";

  imports = [ "${microvmConfiguration.outputs.ecosystemSrc}/nixos-modules/microvm" ];
}
