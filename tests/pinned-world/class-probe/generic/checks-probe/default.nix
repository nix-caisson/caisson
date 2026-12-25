# SPDX-License-Identifier: MIT
#
# The module `checks-probe`, registered in the class generic. In a
# configuration listed in tests/pinned-world/class-probe-checks.nix it
# declares the check `checks-probe`, declares the check
# `checks-probe-off` and turns it off, and turns off each check that
# the file lists for the configuration. A flake-parts or structural
# configuration declares them under `perSystem`. Another configuration
# declares no check.
{ ... }:
{ lib, _class, ... }:
let
  manifest = lib.caisson-core.evalManifest or null;
  recorded = import ../../../class-probe-checks.nix;
  key = if manifest == null then null else "${manifest.type}.${toString manifest.name}";
  marker =
    name:
    derivation {
      inherit name;
      system = "x86_64-linux";
      builder = "/bin/sh";
      args = [
        "-c"
        "echo > $out"
      ];
    };
  checks = {
    checks-probe = {
      derivation = marker "checks-probe";
      category = "eval";
    };
    checks-probe-off = {
      derivation = marker "checks-probe-off";
      category = "eval";
      enable = false;
    };
  }
  // lib.genAttrs recorded.${key} (_: {
    enable = false;
  });
in
if key == null || !(recorded ? ${key}) then
  { }
else if _class == "flake" || _class == "structural" then
  { perSystem.caisson.checks = checks; }
else
  { caisson.checks = checks; }
