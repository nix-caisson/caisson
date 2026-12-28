# SPDX-License-Identifier: MIT
{
  description = "Basic composition test for caisson";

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
    inputs@{
      self,
      nixpkgs,
      flake-parts,
      parent,
      ...
    }:
    let
      # Compose a library with mkLib. parent.lib has the framework
      # namespaces of the composed library (`caisson`, `caisson-core`).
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
      # Convention: config lives in configs/<integration>/<name>
      configModule = lib.caisson.flake-parts.mkModule ./configs/flake-parts/basic-composition;
    };
}
