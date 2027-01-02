# SPDX-License-Identifier: MIT
#
# The package overlay registry's export selector: what of the entries
# registered through mkLib's `pkgOverlays` leaves the project. The
# selected entries are published as they are registered, keys and
# imports included, which is what a consumer's `projects` merge takes.
{ config, lib, ... }:
let
  # The project each registered package overlay came from, by name:
  # null for a local registration.
  projects = config.caisson.manifest.pkgOverlayProjects or { };
in
{
  options.caisson.pkgOverlays = {

    export.enabled = lib.mkOption {
      type = lib.types.bool;
      default = true;
      example = false;
      description = ''
        This option turns the export of the project's package overlays
        on or off.

        When enabled, the package overlays selected by
        [`caisson.pkgOverlays.exported`](#caissonpkgoverlaysexported)
        are exported. They are in the manifest. `mkLib` takes them from
        there for each entry of `projects`, and registers each as
        `<project>/<name>`. A package overlay is an entry in the shape
        caisson registers, so there is no `pkgOverlays` output. A
        flake-parts configuration that imports the `flake` module
        `caisson/nixpkgs`, which the `flake` module `caisson/default`
        imports, publishes the exported package overlays as plain
        overlays in the flake's `overlays` output.
      '';
    };

    exported = lib.mkOption {
      type = lib.types.functionTo (lib.types.lazyAttrsOf lib.types.raw);
      # The entries are told apart by name, so an entry that throws
      # when it is forced fails only what forces it.
      default = lib.filterAttrs (name: _: (projects.${name} or null) == null);
      defaultText = lib.literalMD "the package overlays that the composition registers itself";
      example = lib.literalExpression "overlays: { inherit (overlays) default; }";
      description = ''
        This selector chooses which registered package overlays the
        project exports.

        The function receives the package overlay registry, the
        `pkgOverlays` argument to `mkLib` with entries from consumed
        projects under `<project>/<name>`, and returns the entries to
        publish. A package overlay that came from an entry of
        `projects`, registered as `<project>/<name>`, is exported only
        when the function names it.
      '';
    };

  };

  config = {
    caisson.exports.pkgOverlays =
      if config.caisson.pkgOverlays.export.enabled then
        config.caisson.pkgOverlays.exported (config.caisson.manifest.pkgOverlays or { })
      else
        { };
  };
}
