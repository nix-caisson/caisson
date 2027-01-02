# SPDX-License-Identifier: MIT
#
# A caisson-disko module for a disk layout on the hardware of a
# caisson-facter configuration, which is a layout nested in the
# caisson-facter configuration. It declares `facter.report`, the facter report of the
# hardware, at the path the report has in the caisson-facter class,
# and defines it from the report the caisson-facter configuration
# checked. Each value of the report is defined at default priority at
# its attribute path, so a module of the layout that defines one value
# replaces that value and keeps the others. A definition of a list
# replaces the list whole.
#
# The module defines no other option of the layout. A module of the
# layout can compute the disks it lays out from `config.facter.report`,
# as nixpkgs' `hardware.facter` modules compute NixOS settings from
# `config.hardware.facter.report` in a NixOS configuration.
#
# The default module of the caisson-facter class adds this module to
# the nearest disk layouts nested in a caisson-facter configuration
# with no NixOS configuration between them. A layout nested in a NixOS
# configuration, such as the disk of an image or a guest, is not on
# that hardware and does not get it. A layout that passes
# `moduleImports` selects its modules itself, and then it lists this
# module itself.
{ ... }:
{ lib, ... }:
let
  hardware =
    lib.caisson-core.evalManifest.nearest.caisson-facter or (throw ''
      caisson's `caisson-facter-hardware` caisson-disko module gives a disk layout
      the facter report of the hardware it is on, and this layout is not
      nested in a caisson-facter configuration.
    '');
in
{
  _file = "caisson:caisson-facter-hardware";

  options.facter.report = lib.mkOption {
    type = lib.types.attrsOf lib.types.anything;
    default = { };
    description = ''
      The facter report of the hardware the layout is on: the
      `facter.report` of the nearest caisson-facter configuration above
      the layout, each value at default priority.
    '';
  };

  config.facter.report = lib.mapAttrsRecursive (_path: lib.mkDefault) hardware.outputs.report;
}
