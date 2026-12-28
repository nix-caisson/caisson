# SPDX-License-Identifier: MIT
#
# Cases over what the library of the caisson top holds outside the build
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
  testReadingAPinNamesTheSandbox = {
    expr = dependencies.nixpkgs.pin.url;
    expectedError = {
      type = "ThrownError";
      msg = "runs the tests in the build sandbox, where no pin reader runs";
    };
  };
}
