# SPDX-License-Identifier: MIT
{ lib, ... }:
let
  types = import ./types.nix { inherit lib; };
in
{
  options.caisson.manifest = lib.mkOption {
    type = types.manifest;
    readOnly = true;
    default =
      if lib.caisson.evalManifest != null then lib.caisson.evalManifest else lib.caisson.libManifest;
    defaultText = lib.literalMD "the composed library's `lib.caisson.evalManifest`, or its `lib.caisson.libManifest` in an evaluation that has none";
    description = ''
      A module gets this configuration's manifest from
      `caisson.manifest`. The manifest is the data caisson records about
      the configuration, and topside evaluates it.

      It is an attribute set that describes the configuration and the
      library it was evaluated with:

      - `type`, `name`, `parent`, and `children` place the configuration
        among the other configurations in the project.
      - `dependencies` and `systems` are the values given to `mkLib`.
        `projects` and `defaultEcosystemSrc` are what the `mkLib`
        functions of those names returned for the dependencies.
      - `libOverlays`, `modules`, `pkgOverlays`, `evalDataDirs`, and
        `sourceDirs` are the registries. Entries from `projects` are named
        `<project>/<name>`, and an entry the project registers itself
        wins over an entry from `projects` with the same name.

      Every configuration that an integration evaluates has a manifest.
      In each of them other than a package config, such as a
      structural, flake-parts, NixOS, or home-manager configuration, a
      module gets the manifest from this option. Forcing the option
      type-checks the manifest. The `flake.modules` and
      `flake.overlays` outputs are taken from the manifest. The
      flake-parts `systems` option defaults to the `systems` list in
      the manifest
      (`modules/flake/core/caisson/systems.nix`). When the composition
      declares no systems, the manifest holds null as `systems`, the
      option defaults to the empty list, and the flake has no per-system
      outputs.

      A top configuration is the configuration with no parent that an
      integration's `mkTopConfiguration` finalizes. A flake-parts or
      structural top configuration evaluates into the outputs, and by
      default it is the configuration registered under the project
      name, such as `configs/flake-parts/my-project/default.nix`. The
      manifest of a flake-parts or structural top configuration also
      holds three records. The export record lists what the top
      configuration publishes, the check record lists the checks it
      gathers, and the check category record lists the categories
      declared for those checks.
    '';
  };
}
