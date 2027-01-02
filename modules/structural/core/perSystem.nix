# SPDX-License-Identifier: MIT
#
# The system-specific part of a structural configuration, as
# flake-parts has `perSystem` for a flake: a module that is evaluated
# once for each system the children of the configuration are
# evaluated for, and whose result for each system is under
# `allSystems.<system>` (./allSystems.nix). `caisson.checks` is
# declared there, since a check is a derivation for a single system.
#
# The modules of `perSystem` take these module arguments beside
# `config`, `options` and `lib`:
#
# - `system`, the system `perSystem` is evaluated for;
# - `pkgSets`, the package set of every package config of the tree
#   that builds one for that system, by the name of the package config;
# - `pkgs`, the set that the selection of the configuration picks, as
#   `defaultPkgs` selects it, from the sets of every package config of
#   the tree for that system. Picking a package config that builds no
#   set for that system fails with a message that names it.
#
# The check of definitions of options that do not exist
# (`_module.check`) of `perSystem` follows that of the structural
# configuration. caisson takes the checks of a structural
# configuration nested in a top configuration from an evaluation of the
# configuration with the check off, so the checks of a configuration
# whose `perSystem` defines an option that does not exist are listed,
# and fail where they are forced
# (`lib.caisson.integrations.deferOptionCheckFollowing`).
{ lib, config, ... }:
let
  integrations = lib.caisson.integrations;
  configurationCheck = config._module.check;
  manifest = lib.caisson-core.evalManifest;

  # The package set of every package config that builds one for
  # `system`, by the name of the package config.
  pkgSetsFor =
    system:
    builtins.mapAttrs (_: packageConfig: packageConfig.children.nixpkgs.${system}.value) (
      lib.filterAttrs (_: packageConfig: packageConfig.children.nixpkgs ? ${system}) (
        if manifest == null then { } else manifest.pkgSets or { }
      )
    );

  # The module arguments of `perSystem` for `system`, and its check
  # of definitions.
  argumentsFor = system: {
    _file = "caisson-structural:perSystem";
    _module.check = lib.mkDefault configurationCheck;
    _module.args = {
      pkgSets = pkgSetsFor system;
      pkgs =
        let
          messages = {
            context = "caisson.structural";
            what = "the `perSystem` of the structural configuration for ${system}";
          };
        in
        integrations.pkgSetOf messages manifest (integrations.pkgSetsForSystem messages manifest system);
    };
  };

  # The checks of the configuration for a system.
  checks =
    { config, options, ... }:
    {
      _file = "caisson-structural:perSystem";
      options.caisson.checks = lib.mkOption {
        type = lib.types.attrsOf lib.caisson.types.check;
        default = { };
        example = lib.literalExpression ''
          {
            evaluates = {
              derivation = pkgs.runCommand "evaluates" { } "touch $out";
              category = "eval";
              description = "the configurations nested in the structural configuration evaluate";
            };
          }
        '';
        description = ''
          The checks of the structural configuration for this system, by
          name. An entry with a `derivation` declares a check, and it
          names its `category`. A check is gathered under
          `checks.<system>` of the outputs of the top configuration, under its
          name where no other check gathered for any system has that
          name, and otherwise under the names of the configurations at
          which the paths of those checks fork and its name, separated by
          `/`, as configurations are named in an output keyed by system.
          A check whose path ends where the paths fork keeps its name.
          The name is the same under every system.
        '';
      };

      options.caisson.checkDeclarations = lib.mkOption {
        type = lib.types.raw;
        internal = true;
        readOnly = true;
        description = ''
          The checks of the structural configuration for this system, by
          name, as the structural integration records them, each with
          its `derivation`, `category`, `description`, `enable` and
          `code`, the positions of the definitions that declare it.
        '';
      };

      config.caisson.checkDeclarations = integrations.checkDeclarationsOf {
        option = options.caisson.checks;
        value = config.caisson.checks;
      };
    };
in
{
  options.perSystem = lib.mkOption {
    type = lib.types.deferredModule;
    default = { };
    example = lib.literalExpression ''
      { pkgs, ... }: {
        caisson.checks.evaluates = {
          derivation = pkgs.runCommand "evaluates" { } "touch $out";
          category = "eval";
        };
      }
    '';
    description = ''
      The system-specific part of the structural configuration: a module
      evaluated once for each system the children of the configuration
      are evaluated for, with `system`, `pkgs` and `pkgSets` among its
      module arguments. Its result for each system is
      `allSystems.<system>`.
    '';
    apply =
      module: system:
      (lib.evalModules {
        class = "perSystem";
        prefix = [
          "perSystem"
          system
        ];
        specialArgs = { inherit system; };
        modules = [
          module
          checks
          (argumentsFor system)
        ];
      }).config;
  };
}
