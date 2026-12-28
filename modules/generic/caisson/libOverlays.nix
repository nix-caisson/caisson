# SPDX-License-Identifier: MIT
{ config, lib, ... }:
let
  types = import ./types.nix { inherit lib; };
  # The project each registered lib overlay came from, by name: null
  # for a local registration.
  projects = config.caisson.manifest.libOverlayProjects or { };
in
{
  options.caisson.libOverlays = {

    export.enabled = lib.mkEnableOption "lib overlay export";
    exported = lib.mkOption {
      type = lib.types.functionTo types.libOverlays;
      description = ''
        Function that selects which registered library overlays to
        export. Receives the set of overlays registered via `mkLib` and
        returns the subset to publish. Defaults to the overlays this
        composition registers itself: an entry a consumed project
        contributed (`<project>/<name>`) or caisson-core publishes into
        every composition leaves only when a selector names it.
      '';
    };

  };

  config = {
    caisson.libOverlays = {
      export.enabled = lib.mkDefault true;
      # The entries are told apart by name, so an entry that throws
      # when it is read fails only what reads it.
      exported = lib.mkDefault (lib.filterAttrs (name: _: (projects.${name} or null) == null));
    };

    caisson.exports.libOverlays =
      if config.caisson.libOverlays.export.enabled then
        config.caisson.libOverlays.exported config.caisson.manifest.libOverlays
      else
        { };

  };
}
