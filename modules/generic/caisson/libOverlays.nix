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

    export.enabled = lib.mkOption {
      type = lib.types.bool;
      default = true;
      example = false;
      description = ''
        This option turns the export of the project's
        [library overlays](../concepts/library-overlays.md) on or off.

        When enabled, the lib overlays selected by
        [`caisson.libOverlays.exported`](#caissonliboverlaysexported)
        are exported. They are in the manifest. `mkLib` takes them from
        there for each entry of `projects`, and registers each as
        `<project>/<name>`. A lib overlay is an entry in the shape
        caisson registers, so there is no `libOverlays` output.
      '';
    };

    exported = lib.mkOption {
      type = lib.types.functionTo types.libOverlays;
      # The entries are told apart by name, so an entry that throws
      # when it is forced fails only what forces it.
      default = lib.filterAttrs (name: _: (projects.${name} or null) == null);
      defaultText = lib.literalMD "the lib overlays that the composition registers itself";
      example = lib.literalExpression "overlays: { inherit (overlays) default; }";
      description = ''
        This selector chooses which registered library overlays the
        project exports.

        The function receives the set of overlays registered through
        `mkLib` and returns the overlays to export, an attribute set of
        lib overlays merged as one attribute set, each entry checked
        when it is forced. A lib overlay that came from an entry of
        `projects`, registered as `<project>/<name>`, is exported only
        when the function names it. So is an entry that caisson-core
        publishes into every composition.
      '';
    };

  };

  config = {
    caisson.exports.libOverlays =
      if config.caisson.libOverlays.export.enabled then
        config.caisson.libOverlays.exported config.caisson.manifest.libOverlays
      else
        { };

  };
}
