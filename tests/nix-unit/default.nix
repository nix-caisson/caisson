# SPDX-License-Identifier: MIT
#
# The nix-unit integration over a flake-parts caisson top evaluated for
# x86_64-linux and aarch64-linux (configs/flake-parts/nix-unit). `inputs` is
# the dependency pool of the checks configuration of caisson, with
# `caisson` set to the flake of caisson.
#
# The caisson top declares the nix-unit configurations `passing` and
# `failing`. The check record holds the check `unit` of each, of the
# category `unit`, for both systems, under `passing/unit` and
# `failing/unit`, since the checks share their name. The check of
# `passing` builds for
# x86_64-linux: nix-unit runs its cases in the build sandbox over the
# library composed again there. The check of `failing` fails to build,
# and its log reports the failing case as failed and the passing case
# as passed.
#
# A second caisson top (input-cycle) depends on the flake `a`, whose
# input `b` has `a` as its input. Its nix-unit configuration
# `input-cycle` builds: the sandbox evaluates the cycle again and its
# cases read around it.
{ inputs }:
let
  core = inputs.caisson.lib.caisson-core;

  system = "x86_64-linux";

  pkgs = inputs.nixpkgs.legacyPackages.${system};

  lib = core.mkLib {
    name = "nix-unit";
    dependencies = {
      inherit (inputs) nixpkgs flake-parts;
    };
    systems = [
      "x86_64-linux"
      "aarch64-linux"
    ];
    projects = _dependencies: { caisson = inputs.caisson; };
    defaultEcosystemSrc = dependencies: {
      nixpkgs-lib = dependencies.nixpkgs;
    };
    inherit (inputs.caisson.lib.caisson.conventions ./.) configs;
    pkgSets = lib: {
      default = lib.caisson.nixpkgs.mkConfiguration { };
    };
  };

  top = lib.caisson.flake-parts.mkTopConfiguration { };

  record = top.caisson.manifest.checkRecord;

  categories = builtins.mapAttrs (
    _: entries:
    builtins.mapAttrs (_: entry: entry.category) (builtins.removeAttrs entries [ "registries" ])
  ) record;

  expectedCategories = {
    "failing/unit" = "unit";
    "passing/unit" = "unit";
  };

  failing = pkgs.testers.testBuildFailure top.checks.${system}."failing/unit";

  # The caisson top that `import dependencies.<name>` returns is a value
  # with no source tree. Evaluating the check of a nix-unit
  # configuration refuses such a project. The sandbox evaluates each
  # project again from its source tree.
  importedProjectLib = core.mkLib {
    name = "nix-unit";
    dependencies = {
      inherit (inputs) nixpkgs flake-parts;
    };
    systems = [ "x86_64-linux" ];
    projects = _dependencies: {
      caisson = inputs.caisson;
      imported = import ../unit/fixtures/pins-projects/project;
    };
    defaultEcosystemSrc = dependencies: {
      nixpkgs-lib = dependencies.nixpkgs;
    };
    inherit (inputs.caisson.lib.caisson.conventions ./.) configs;
    pkgSets = lib: {
      default = lib.caisson.nixpkgs.mkConfiguration { };
    };
  };

  importedProjectCheck =
    (importedProjectLib.caisson.flake-parts.mkTopConfiguration { }).checks.${system}."passing/unit";

  inherit (inputs.caisson.lib.caisson) callFlake;
  cycleA = callFlake {
    src = ./input-cycle/sources/a;
    inputs.b = cycleB;
  };
  cycleB = callFlake {
    src = ./input-cycle/sources/b;
    inputs.a = cycleA;
  };

  inputCycleLib = core.mkLib {
    name = "input-cycle";
    dependencies = {
      inherit (inputs) nixpkgs flake-parts;
      cycle = cycleA;
    };
    systems = [ "x86_64-linux" ];
    projects = _dependencies: { caisson = inputs.caisson; };
    defaultEcosystemSrc = dependencies: {
      nixpkgs-lib = dependencies.nixpkgs;
    };
    inherit (inputs.caisson.lib.caisson.conventions ./input-cycle) configs;
    pkgSets = lib: {
      default = lib.caisson.nixpkgs.mkConfiguration { };
    };
  };

  inputCycleCheck = (inputCycleLib.caisson.flake-parts.mkTopConfiguration { }).checks.${system}.unit;
in
assert
  !(builtins.tryEval importedProjectCheck.drvPath).success
  || throw "the check of a nix-unit configuration whose library imports a project evaluated";
assert
  categories == {
    x86_64-linux = expectedCategories;
    aarch64-linux = expectedCategories;
  }
  || throw "the check record of the nix-unit test holds the categories ${builtins.toJSON categories}";
pkgs.runCommand "nix-unit-integration"
  {
    passing = top.checks.${system}."passing/unit";
    inherit failing;
    inputCycle = inputCycleCheck;
  }
  ''
    grep -qF '❌ testFailsOnPurpose' $failing/testBuildFailure.log
    grep -qF '✅ testPasses' $failing/testBuildFailure.log
    touch $out
  ''
