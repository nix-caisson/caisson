# SPDX-License-Identifier: MIT
#
# The composition the nixos integration's entry points share, and the
# nixos-minimal integration takes through `lib.caisson.nixos.compose`:
# the definition of the library, the module list, the special
# argument `lib`, the system and the package set, so the evaluators of the
# class cannot express different NixOS configurations from the same
# arguments.
#
# It is a function of what the configuration is evaluated with: `lib`,
# the library its modules run on, and `manifest`, the manifest of the
# configuration. A NixOS configuration has an evaluation result for
# each system its parent evaluates its children for, so the manifest is
# that of the evaluation for one system: the name, the system and the
# package sets come from it.
{
  context,
  # Whether the evaluation carries NixOS' nixpkgs module.
  nixpkgsModule ? true,
  # The integration the configuration belongs to, whose registered
  # configurations it is found among by name.
  integration ? "nixos",
}:
{ lib, manifest }:
args:
let
  selection = lib.caisson.integrations;

  # The name of the configuration being evaluated.
  name = manifest.name or null;

  # The system the configuration is evaluated for.
  inherit (manifest) system;

  what =
    if name != null then
      "the NixOS configuration `${name}` for ${system}"
    else
      "this NixOS configuration for ${system}";

  # The package sets available to the configuration, each for the
  # system it is evaluated for, by package config name.
  pkgSets = selection.pkgSetsForSystem { inherit context what; } manifest system;

  # The set the configuration runs on: the package set selection that
  # applies to its manifest, applied to those.
  pkgs = selection.pkgSetOf { inherit context what; } manifest pkgSets;

  # eval-config evaluations carry the nixpkgs module, so the set lands
  # on `nixpkgs.pkgs`, at the priority of `mkDefault`; a configuration
  # evaluated without that module takes it as the `pkgs` module argument
  # instead.
  # It is keyed, so the history of the evaluation names it.
  pkgSetModule = selection.caissonModule {
    key = "caisson.nixos.pkgSet";
    file = "caisson-nixos:pkgSet";
    module =
      { lib, ... }:
      {
        _file = "caisson-nixos:pkgSet";
        config =
          if nixpkgsModule then
            { nixpkgs.pkgs = lib.mkDefault pkgs; }
          else
            { _module.args.pkgs = lib.mkDefault pkgs; };
      };
  };

  registry = lib.caisson.modules.nixos or { };
  # The framework module of the class, forced.
  coreModules = selection.frameworkModules "nixos" registry;
  moduleImports = selection.moduleImportsOf "nixos" { inherit lib manifest; } args;

  # The configuration's module: the module passed, else the
  # configuration registered for the integration under the
  # configuration's name (`configs/nixos/<name>`,
  # `configs/nixos-minimal/<name>`).
  # The special arguments, and the module that refuses the
  # configuration where they name one caisson supplies.
  special = selection.ecosystemSpecialArgsOf {
    inherit context;
  } { inherit lib; } args;

  configModule = selection.configModuleOf {
    inherit lib name integration;
    configModule = args.configModule or null;
  };
in
{
  inherit system pkgSets what;
  # The composed library is what a NixOS evaluation of this class runs
  # on, whichever evaluator of the class performs it.
  inherit lib;
  modules =
    coreModules
    ++ moduleImports registry
    ++ (if configModule == null then [ ] else [ configModule ])
    ++ [ pkgSetModule ]
    ++ special.modules;
  # The special arguments: the `lib` argument every module receives,
  # joined by those the `WithEcosystemArgs` variant gives in
  # `ecosystemArgs.specialArgs`. `evalModules` builds the `lib`
  # argument from the `lib` its `lib/modules.nix` closed over, which is
  # the fixpoint the `nixpkgs-lib` entry took rather than the library
  # this composition built, and `// specialArgs` in that file is where
  # a caller says otherwise. Naming it here is what puts the composed
  # library in front of the modules.
  #
  # Where they name one caisson supplies, `modules` holds the module
  # that refuses the configuration.
  specialArgs = special.value;
}
