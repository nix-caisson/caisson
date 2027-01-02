# SPDX-License-Identifier: MIT
# A consumer that gets the nixpkgs machinery through the registry but
# declares no package sets and no systems in its mkLib call, so mkLib
# gives it no package config: `pkgs` stays the default flake-parts
# provides and the `pkgSets` argument is empty. The composition
# declares no name and registers no packages, which the nixpkgs flake
# module accepts.
{ ... }:
{ ... }:
{
  systems = [ "x86_64-linux" ];

  perSystem =
    { pkgs, pkgSets, ... }:
    {
      checks.nixpkgs-no-pkg-sets-success =
        assert pkgSets == { };
        assert pkgs ? runCommand;
        pkgs.runCommand "nixpkgs-no-pkg-sets-success" { } "touch $out";
    };
}
