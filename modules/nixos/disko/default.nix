# SPDX-License-Identifier: MIT
#
# A NixOS module that imports the NixOS module of disko, for a NixOS
# configuration that writes its disk layout itself, as `disko.devices`,
# the way disko's NixOS form has it. The system and its layout are then
# a single NixOS configuration, and disko's tools evaluate it as they evaluate any NixOS
# configuration that imports disko's module: disko's command finds
# `config.disko.devices` and the scripts under `system.build`,
# `disko-install` replaces the disks with `extendModules`, and disko's
# image builder and install test extend the configuration.
#
# A NixOS configuration selects this module by name, as `disko`, or as
# `caisson/disko` in a flake that lists caisson in `projects`.
#
# The disko source is the source the composition declares or pins under
# the name `disko`, taken from the library of the NixOS configuration.
{ ... }:
{ lib, ... }:
let
  found = lib.caisson-core.ecosystemSrc "disko";

  ecosystem = {
    name = "disko";
    context = "caisson's `disko` NixOS module";
    # The source this module resolves comes from the composition
    # alone.
    argument = null;
    holds = [ "module.nix" ];
  };

  src =
    if found == null then
      throw ''
        caisson's `disko` NixOS module needs the disko source.
        Return a `disko` from the `defaultEcosystemSrc` function of the mkLib
        call, or pin a source named `disko` in the `dependencies` passed to
        mkLib.
      ''
    else
      lib.caisson.integrations.resolveEcosystemSrc ecosystem { };

  # The refusal of a source of the wrong kind, which refuses this NixOS
  # configuration alone (`refusalModule`), or null.
  refusal =
    if found == null then null else lib.caisson.integrations.ecosystemSrcRefusalOf ecosystem { };
in
{
  _file = "caisson:disko";
  imports =
    if refusal != null then
      [ (lib.caisson.integrations.refusalModule refusal) ]
    else
      [ "${src}/module.nix" ];
}
