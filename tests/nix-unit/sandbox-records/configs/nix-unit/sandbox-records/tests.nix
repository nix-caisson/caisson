# SPDX-License-Identifier: MIT
#
# Cases over what the library of the top configuration holds outside the build
# sandbox, as the library composed again in the sandbox holds it. The
# test of the nix-unit integration (tests/nix-unit) asserts the same
# values of the library outside the sandbox.
{
  lib,
  manifest,
  dependencies,
}:
{
  # The default updater that `upgrades` of the library declares.
  testTheManifestRecordsTheDeclaredUpdater = {
    expr = manifest.dependencies.nixpkgs.upgrade.updater;
    expected = "release";
  };
  # A root has fixed names, each null where the pin reader has no value.
  testTheRootHasItsFixedNames = {
    expr = {
      inherit (manifest.root) rev dirtyRev narHash;
    };
    expected = {
      rev = null;
      dirtyRev = null;
      narHash = "sha256-ROOT";
    };
  };
  # The root's `path` is the directory of the top configuration in the store
  # copy of its root, as a path value.
  testTheRootPathIsInTheStoreCopy = {
    expr = {
      isPath = builtins.isPath manifest.root.path;
      name = baseNameOf (toString manifest.root.path);
      holdsTheKey = builtins.pathExists (manifest.root.path + "/eval-data-dirs/ssh-keys/admins/key.pub");
    };
    expected = {
      isPath = true;
      name = "sandbox-records";
      holdsTheKey = true;
    };
  };
  # Each pinned source has the names of its pin, and reading the pin
  # fails with a message that names the sandbox.
  testEachPinnedSourceHasItsPin = {
    expr = [
      (dependencies.nixpkgs ? pin)
      (lib.caisson.dependencies.nixpkgs ? pin)
      (manifest.dependencies.flake-parts.pin ? url)
    ];
    expected = [
      true
      true
      true
    ];
  };
  # The eval data directory and the source directory the library
  # registers (eval-data-dirs, source-dirs). The eval data directory is
  # the directory itself, and the source directory is its copy in the
  # store, the store path it has outside the sandbox.
  testTheEvalDataDirIsRegistered = {
    expr = {
      names = builtins.attrNames lib.caisson.evalDataDirs.ssh-keys;
      isPath = builtins.isPath lib.caisson.evalDataDirs.ssh-keys.admins;
      key = builtins.readFile (lib.caisson.evalDataDirs.ssh-keys.admins + "/key.pub");
    };
    expected = {
      names = [ "admins" ];
      isPath = true;
      key = "ssh-ed25519 AAAA admin\n";
    };
  };
  testTheSourceDirIsRegistered = {
    expr = {
      names = builtins.attrNames lib.caisson.sourceDirs.crates;
      path = lib.caisson.sourceDirs.crates.app;
      main = builtins.readFile (lib.caisson.sourceDirs.crates.app + "/main.rs");
    };
    expected = {
      names = [ "app" ];
      path = "${builtins.storeDir}/q3qrf19rlfkccc5k410q53pb2xlv2qpb-app-source";
      main = "fn main() {}\n";
    };
  };
  testTheManifestRecordsTheDataDirs = {
    expr = {
      evalDataDirs = builtins.mapAttrs (_: builtins.attrNames) manifest.evalDataDirs;
      sourceDirs = builtins.mapAttrs (_: builtins.attrNames) manifest.sourceDirs;
    };
    expected = {
      evalDataDirs.ssh-keys = [ "admins" ];
      sourceDirs.crates = [ "app" ];
    };
  };
  testReadingAPinNamesTheSandbox = {
    expr = dependencies.nixpkgs.pin.url;
    expectedError = {
      type = "ThrownError";
      msg = "runs the tests in the build sandbox, where no pin reader runs";
    };
  };
}
