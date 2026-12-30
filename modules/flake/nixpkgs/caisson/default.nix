# SPDX-License-Identifier: MIT
{ ... }:
{
  config,
  lib,
  ...
}:
let
  # The package entries mkLib recorded from its `packages` registry,
  # each with the project's name: the packages the `packages` output
  # publishes, read back from the package set of each system.
  packageEntries = lib.caisson-core.libManifest.packages or [ ];

  # The package overlay registry mkLib holds, and the function that
  # turns a selection of its entries into the overlays to apply.
  inherit (lib.caisson-core) pkgOverlaysFor;

  # The registry entries the export selector chose, as plain nixpkgs
  # overlays under their names, each with the entries it imports
  # composed in, so a consumer that is not caisson gets a working
  # overlay.
  exportedRegistryOverlays = builtins.mapAttrs (
    _: entry: lib.composeManyExtensions (pkgOverlaysFor [ entry ])
  ) config.caisson.exports.pkgOverlays;

  # The package configs declared in mkLib's `pkgSets`, each with a set
  # per system among its children; a config without a set for a
  # system has none there. A composition that does not select the
  # nixpkgs integration has no package configs.
  packageConfigs = (lib.caisson.nixpkgs or { }).pkgSets or { };
  pkgSetsForSystem =
    system:
    builtins.mapAttrs (_: packageConfig: packageConfig.children.nixpkgs.${system}.value) (
      lib.filterAttrs (_: packageConfig: packageConfig.children.nixpkgs ? ${system}) packageConfigs
    );
in
{

  options.caisson.nixpkgs = {

    pkgs = {
      export.enabled = lib.mkEnableOption "legacyPackages export";
    };

  };

  config = {
    # The `overlays` output: the package overlay registry's exported
    # entries as plain overlays.
    flake.overlays = lib.mkIf (exportedRegistryOverlays != { }) exportedRegistryOverlays;
    perSystem =
      { pkgs, system, ... }:
      {
        _module.args =
          let
            pkgSets = pkgSetsForSystem system;
          in
          {
            # Every package config's set for this system, by config
            # name, the only place a bare `pkgSets` module argument is
            # set.
            inherit pkgSets;
          };
        legacyPackages = lib.mkIf config.caisson.nixpkgs.pkgs.export.enabled pkgs;
        # The `packages` output: each package of the `packages`
        # registry, read back from this system's set and keyed by its
        # attribute path (`"kdePackages.qtTopside"`).
        packages = lib.mkIf (packageEntries != [ ]) (
          lib.caisson.nixpkgs.mkPackagesOutput packageEntries pkgs
        );
      };
  };

}
