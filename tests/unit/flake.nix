# SPDX-License-Identifier: MIT
{
  description = "Unit tests for caisson library overlays";

  inputs = {
    # Standalone equivalent (without shared deps infrastructure):
    #   nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
    #   nixpkgs-lib.url = "github:nix-community/nixpkgs.lib";
    #   flake-parts.url = "github:hercules-ci/flake-parts";
    #   nix-unit.url = "github:nix-community/nix-unit";
    #   parent.url = "github:nix-caisson/caisson";

    deps.url = "path:../../eval-data-dirs/flake-pins/dev-dependencies";

    # Source-only: the tests register the parent's overlay files into
    # their composition and never evaluate the parent's outputs
    # (which would force the parent's caisson-core pin).
    parent.url = "path:../..";
    parent.flake = false;

    nixpkgs.follows = "deps/nixpkgs";
    nixpkgs-lib.follows = "deps/nixpkgs-lib";
    flake-parts.follows = "deps/flake-parts";
    nix-unit.follows = "deps/nix-unit";

    flake-parts.inputs.nixpkgs-lib.follows = "nixpkgs";
    nix-unit.inputs.nixpkgs.follows = "nixpkgs";
    nix-unit.inputs.flake-parts.follows = "flake-parts";

    # The tests compose with the caisson-core of `deps`. In the checks
    # of caisson, `deps` holds the inputs of the checks configuration,
    # whose caisson-core is the caisson-core that the lock of caisson
    # names. A standalone evaluation of this flake takes the
    # caisson-core of eval-data-dirs/flake-pins/dev-dependencies.
    caisson-core.follows = "deps/caisson-core";

  };

  outputs =
    inputs@{
      self,
      nixpkgs,
      flake-parts,
      nix-unit,
      parent,
      ...
    }:
    let
      core = inputs.caisson-core.lib.caisson-core;
      # The pin readers and the root readers of the parent, read by
      # path like its overlays.
      pins = import (parent.outPath + "/lib-overlays/framework/pins");
      roots = import (parent.outPath + "/lib-overlays/framework/roots.nix");
      lib = core.mkLib {
        dependencies = pins.flake inputs;
        root = roots.flake self ./.;
        # Registered from the parent's source path: a flake cannot
        # reference files outside its tree, and reading the
        # source forces none of the parent's outputs. The overlays
        # and the modules register together, since an overlay
        # registered from its file reads the registry of the
        # composition that registered it (the framework module of
        # its class, `modules.<class>.core`, among others).
        modules = lib: lib.caisson-core.mkModules (parent.outPath + "/modules");
        libOverlays = lib: lib.caisson-core.mkLibOverlays (parent.outPath + "/lib-overlays");
      };
    in
    lib.caisson.flake-parts.mkTopConfiguration {
      configModule = lib.caisson.flake-parts.mkModule ./configs/flake-parts/unit-tests;
    };
}
