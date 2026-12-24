# SPDX-License-Identifier: MIT
#
# A NixOS module for a NixOS configuration that runs on the hardware of
# a caisson-facter configuration, which is a NixOS configuration nested
# in the caisson-facter configuration. It hands the facter report of the hardware,
# checked by the caisson-facter configuration, to nixpkgs'
# `hardware.facter` module as `hardware.facter.report`. Each value of
# the report is defined at default priority at its attribute path, so
# a module of the NixOS configuration that defines one value, such as
# `hardware.facter.report.uefi.supported`, replaces that value and
# keeps the others. A definition of a list replaces the list whole.
# nixpkgs' module turns the report into the NixOS settings of the
# hardware.
#
# The default module of the caisson-facter class adds this module to
# the nearest NixOS configurations nested in a caisson-facter
# configuration. A NixOS configuration that passes `moduleImports`
# selects its modules itself, and then it lists this module itself. A
# module of the NixOS configuration that needs more of its hardware
# reads it through `lib.caisson-core.evalManifest.nearest.caisson-facter`.
{ ... }:
{ lib, ... }:
let
  hardware =
    lib.caisson-core.evalManifest.nearest.caisson-facter or (throw ''
      caisson's `caisson-facter-hardware` NixOS module gives a NixOS configuration
      the facter report of the hardware it runs on, and this NixOS configuration
      is not nested in a caisson-facter configuration.
    '');
in
{
  _file = "caisson:caisson-facter-hardware";

  hardware.facter.report = lib.mapAttrsRecursive (_path: lib.mkDefault) hardware.outputs.report;
}
