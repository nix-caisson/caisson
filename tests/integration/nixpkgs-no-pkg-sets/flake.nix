# SPDX-License-Identifier: MIT
{
  description = "Integration test: nixpkgs flake module with no package sets";

  inputs = {
    # Standalone equivalent (without shared deps infrastructure):
    #   nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
    #   flake-parts.url = "github:hercules-ci/flake-parts";
    #   parent.url = "github:nix-caisson/caisson";

    deps.url = "path:../../../eval-data-dirs/flake-pins/dev-dependencies";

    parent.url = "path:../../..";

    nixpkgs.follows = "deps/nixpkgs";
    flake-parts.follows = "deps/flake-parts";
  };

  outputs =
    inputs@{ self, parent, ... }:
    let
      lib = parent.lib.caisson.mkLib {
        dependencies = parent.lib.caisson.pins.flake inputs;
        root = parent.lib.caisson.roots.flake self ./.;
        defaultEcosystemSrc = dependencies: { nixpkgs-lib = dependencies.nixpkgs; };
        projects = dependencies: {
          caisson = dependencies.parent;
        };
      };
    in
    lib.caisson.flake-parts.mkTopConfiguration {
      # The default default applies caisson/default, which imports the
      # nixpkgs machinery from the `projects` entry `caisson`. This
      # flake configures none of it.
      configModule = lib.caisson.flake-parts.mkModule ./configs/flake-parts/nixpkgs-no-pkg-sets;
    };
}
