# SPDX-License-Identifier: MIT
#
# The nix-unit integration over a flake-parts top configuration evaluated for
# x86_64-linux and aarch64-linux (configs/flake-parts/nix-unit). `inputs` is
# the dependency pool of the checks configuration of caisson, with
# `caisson` set to the flake of caisson.
#
# The top configuration declares the nix-unit configurations `passing` and
# `failing`. The check record holds the check `unit` of each, of the
# category `unit`, for both systems, under `passing/unit` and
# `failing/unit`, since the checks share their name. The check of
# `passing` builds for
# x86_64-linux: nix-unit runs its cases in the build sandbox over the
# library composed again there. The check of `failing` fails to build,
# and its log reports the failing case as failed and the passing case
# as passed.
#
# A second top configuration (input-cycle) depends on the flake `a`, whose
# input `b` has `a` as its input. Its nix-unit configuration
# `input-cycle` builds: the sandbox evaluates the cycle again and its
# cases read around it.
#
# A third top configuration (sandbox-records) has dependencies that
# `pins.flake` read, a root that `roots.flake` gives, a default updater
# that `upgrades` declares, an eval data directory, and a source
# directory. Its nix-unit configuration `sandbox-records` builds: in the
# sandbox, the manifest records the declared updater, the root has its
# fixed names and its `path` in the store copy of the root, each
# pinned source has a `pin` whose fields fail when read, and the library
# registers the eval data directory and the source directory, the
# latter at the store path it has outside. The assertion below checks
# the same values outside the sandbox.
#
# A fourth top configuration (sandbox-paths) has no root, an eval data
# directory registered as a path and one registered as a string, source
# directories below the copy of a directory and below the store path of
# a dependency, and two dependencies that are no flake. Its nix-unit
# configuration `sandbox-paths` builds: in the sandbox, each directory
# is at the path it has outside, the string is the same string, and
# each dependency has the source information it has outside.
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
    configs = lib: lib.caisson.mkModules ./configs;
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

  # The top configuration that `import dependencies.<name>` returns is a value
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
    configs = lib: lib.caisson.mkModules ./configs;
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
    configs = lib: lib.caisson.mkModules ./input-cycle/configs;
    pkgSets = lib: {
      default = lib.caisson.nixpkgs.mkConfiguration { };
    };
  };

  inputCycleCheck = (inputCycleLib.caisson.flake-parts.mkTopConfiguration { }).checks.${system}.unit;

  # The dependencies as `pins.flake` reads them for a flake whose source
  # is the source of caisson, the root that `roots.flake` gives for that
  # flake at the directory sandbox-records, and a default updater
  # declared for one of the dependencies. `conventions` reads the
  # registrations under that directory.
  pinnedSelf = {
    inherit (inputs.caisson) outPath;
    narHash = "sha256-ROOT";
  };
  pinnedInputs = {
    self = pinnedSelf;
    inherit (inputs) nixpkgs flake-parts;
  };
  pinned = inputs.caisson.lib.caisson.pins.flake pinnedInputs;

  sandboxRecordsLib = core.mkLib {
    name = "sandbox-records";
    dependencies = pinned;
    root = inputs.caisson.lib.caisson.roots.flake pinnedInputs ./sandbox-records;
    upgrades.nixpkgs.updater = "release";
    systems = [ "x86_64-linux" ];
    projects = _dependencies: { caisson = inputs.caisson; };
    defaultEcosystemSrc = dependencies: {
      nixpkgs-lib = dependencies.nixpkgs;
    };
    conventions = inputs.caisson.lib.caisson.conventions;
    pkgSets = lib: {
      default = lib.caisson.nixpkgs.mkConfiguration { };
    };
  };

  sandboxRecordsManifest = sandboxRecordsLib.caisson-core.libManifest;
  sandboxRecordsDataDirs = sandboxRecordsLib.caisson;

  # The values the cases of `sandbox-records` expect in the sandbox, as
  # the library holds them outside it.
  sandboxRecordsOutside = {
    updater = sandboxRecordsManifest.dependencies.nixpkgs.upgrade.updater;
    root = {
      inherit (sandboxRecordsManifest.root) rev dirtyRev narHash;
    };
    rootPath = {
      isPath = builtins.isPath sandboxRecordsManifest.root.path;
      name = baseNameOf (toString sandboxRecordsManifest.root.path);
      holdsTheKey = builtins.pathExists (
        sandboxRecordsManifest.root.path + "/eval-data-dirs/ssh-keys/admins/key.pub"
      );
    };
    pins = [
      (pinned.nixpkgs ? pin)
      (sandboxRecordsLib.caisson.dependencies.nixpkgs ? pin)
      (sandboxRecordsManifest.dependencies.flake-parts.pin ? url)
    ];
    evalDataDir = {
      names = builtins.attrNames sandboxRecordsDataDirs.evalDataDirs.ssh-keys;
      isPath = builtins.isPath sandboxRecordsDataDirs.evalDataDirs.ssh-keys.admins;
      key = builtins.readFile (sandboxRecordsDataDirs.evalDataDirs.ssh-keys.admins + "/key.pub");
    };
    sourceDir = {
      names = builtins.attrNames sandboxRecordsDataDirs.sourceDirs.crates;
      path = sandboxRecordsDataDirs.sourceDirs.crates.app;
      main = builtins.readFile (sandboxRecordsDataDirs.sourceDirs.crates.app + "/main.rs");
    };
    manifest = {
      evalDataDirs = builtins.mapAttrs (_: builtins.attrNames) sandboxRecordsManifest.evalDataDirs;
      sourceDirs = builtins.mapAttrs (_: builtins.attrNames) sandboxRecordsManifest.sourceDirs;
    };
  };

  sandboxRecordsCheck =
    (sandboxRecordsLib.caisson.flake-parts.mkTopConfiguration { }).checks.${system}.unit;

  # A library with no root, so each file it registers is named through
  # the store path that holds it, and source directories below a store
  # path: one below the copy of a directory and one below the store path
  # of a dependency. It has two dependencies that are no flake: `tree`,
  # the tree of flake-parts as Nix gives an input with `flake = false`,
  # and `data`, a relative path input that pins.flake-compat reads. It
  # registers an eval data directory as a path and one as a string with
  # the store path of a dependency as its context.
  sandboxPathsLib = core.mkLib {
    name = "sandbox-paths";
    dependencies = {
      inherit (inputs) nixpkgs flake-parts;
      tree =
        let
          inherit (inputs.flake-parts) sourceInfo;
        in
        sourceInfo
        // {
          inherit sourceInfo;
          inherit (sourceInfo) outPath;
        };
      inherit (inputs.caisson.lib.caisson.pins.flake-compat ./sandbox-paths/pins) data;
    };
    systems = [ "x86_64-linux" ];
    projects = _dependencies: { caisson = inputs.caisson; };
    defaultEcosystemSrc = dependencies: {
      nixpkgs-lib = dependencies.nixpkgs;
    };
    configs = lib: lib.caisson.mkModules ./sandbox-paths/configs;
    evalDataDirs =
      lib:
      lib.caisson.mkEvalDataDirs ./sandbox-paths/eval-data-dirs
      // {
        strings.below-a-dependency = "${lib.caisson.dependencies.flake-parts}/lib";
      };
    sourceDirs = lib: {
      below = {
        copy = "${lib.caisson.mkSourceDir ./sandbox-paths/crates}/app";
        dependency = "${lib.caisson.dependencies.flake-parts}/modules";
      };
    };
    pkgSets = lib: {
      default = lib.caisson.nixpkgs.mkConfiguration { };
    };
  };

  sandboxPathsCheck =
    (sandboxPathsLib.caisson.flake-parts.mkTopConfiguration { }).checks.${system}.unit;
in
assert
  sandboxRecordsOutside == {
    updater = "release";
    root = {
      rev = null;
      dirtyRev = null;
      narHash = "sha256-ROOT";
    };
    rootPath = {
      isPath = true;
      name = "sandbox-records";
      holdsTheKey = true;
    };
    pins = [
      true
      true
      true
    ];
    evalDataDir = {
      names = [ "admins" ];
      isPath = true;
      key = "ssh-ed25519 AAAA admin\n";
    };
    sourceDir = {
      names = [ "app" ];
      path = "${builtins.storeDir}/q3qrf19rlfkccc5k410q53pb2xlv2qpb-app-source";
      main = "fn main() {}\n";
    };
    manifest = {
      evalDataDirs.ssh-keys = [ "admins" ];
      sourceDirs.crates = [ "app" ];
    };
  }
  || throw "the library of sandbox-records holds ${builtins.toJSON sandboxRecordsOutside} outside the sandbox";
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
    sandboxRecords = sandboxRecordsCheck;
    sandboxPaths = sandboxPathsCheck;
  }
  ''
    grep -qF '❌ testFailsOnPurpose' $failing/testBuildFailure.log
    grep -qF '✅ testPasses' $failing/testBuildFailure.log
    touch $out
  ''
