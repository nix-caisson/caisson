# SPDX-License-Identifier: MIT
{ ... }:
{
  config,
  lib,
  ...
}:
let
  # The project's name, declared as `name` on mkLib and taken from the
  # manifest the composed library carries (`lib` is that library). It
  # names the flake's package scope (`pkgs.<name>`) that the packages
  # export publishes. A composition that declares none has no such
  # scope, and the message says so where the name is first needed.
  declaredName = lib.caisson-core.libManifest.name or null;
  namespace =
    assert lib.assertMsg (declaredName != null)
      "The nixpkgs flake module names this flake's package scope `pkgs.<name>` after the project's name, but this composition declares no name. Declare `name` in the mkLib call.";
    declaredName;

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
      export.enabled = lib.mkOption {
        type = lib.types.bool;
        default = false;
        example = true;
        description = ''
          This option says whether a flake-parts configuration publishes
          the package set that it selects for each system, `pkgs`, as
          its `legacyPackages` output. The option exists in a
          flake-parts configuration that imports the `flake` module
          `caisson/nixpkgs`, which the `flake` module `caisson/default`
          imports.
        '';
      };
    };

    packages = {
      export.enabled = lib.mkOption {
        type = lib.types.bool;
        default = config.caisson.nixpkgs.pkgs.export.enabled;
        defaultText = lib.literalExpression "config.caisson.nixpkgs.pkgs.export.enabled";
        example = true;
        description = ''
          This option says whether a flake-parts configuration publishes
          the project's package scope as its `packages` output. The
          scope is `pkgs.<name>`, where `<name>` is the `name` given to
          `mkLib`, in the package set that the configuration selects for
          each system. The option exists in a flake-parts configuration
          that imports the `flake` module `caisson/nixpkgs`, which the
          `flake` module `caisson/default` imports.
        '';
      };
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
        packages = lib.mkIf config.caisson.nixpkgs.packages.export.enabled (
          builtins.removeAttrs pkgs."${namespace}" [
            "callPackage"
            "newScope"
            "overrideScope"
            "packages"
          ]
        );
      };
  };

}
