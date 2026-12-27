# SPDX-License-Identifier: MIT
# Eval-weight subject: the tests/integration/nixpkgs-pkg-sets flake
# wired up hermetically from store paths, forcing the derivation of
# `hello` from the package set its package config `default` builds. The
# package set is one full nixpkgs instantiation.
{
  caisson,
  caisson-core,
  flake-parts,
  nixpkgs,
  nixpkgs-lib,
  system,
}:
let
  callFlake = import (caisson + "/lib-overlays/framework/call-flake.nix");

  caissonCoreFlake = callFlake { src = caisson-core; };
  nixpkgsLibFlake = callFlake { src = nixpkgs-lib; };
  flakePartsFlake = callFlake {
    src = flake-parts;
    inputs = {
      nixpkgs-lib = nixpkgsLibFlake;
    };
  };
  nixpkgsFlake = callFlake {
    src = nixpkgs;
    sourceInfo = {
      lastModified = 0;
      lastModifiedDate = "19700101000000";
    };
  };
  caissonFlake = callFlake {
    src = caisson;
    inputs = {
      caisson-core = caissonCoreFlake;
      flake-parts = flakePartsFlake;
      nixpkgs-lib = nixpkgsLibFlake;
    };
  };

  pkgSetsFlake = callFlake {
    src = caisson + "/tests/integration/nixpkgs-pkg-sets";
    inputs = {
      # deps only exists for lock-level input sharing; the outputs do not use it.
      deps = { };
      parent = caissonFlake;
      nixpkgs = nixpkgsFlake;
      flake-parts = flakePartsFlake;
    };
  };
in
pkgSetsFlake.lib.caisson.nixpkgs.pkgSets.default.children.nixpkgs.${system}.value.hello.drvPath
