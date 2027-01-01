# SPDX-License-Identifier: MIT
{
  description = "Integration test final layer for lib closure behavior";

  inputs = {
    deps.url = "path:../../../../eval-data-dirs/flake-pins/dev-dependencies";

    parent.url = "path:../../../../";
    middle-flake.url = "path:../middle-flake";

    nixpkgs.follows = "deps/nixpkgs";
    flake-parts.follows = "deps/flake-parts";
  };

  # `finalMarker`, a formal argument of `outputs` alone, is an input of
  # this flake, so the test that calls it gives it through `overrides`,
  # and the dependencies of this library hold it while those of the
  # middle library do not.
  outputs =
    inputs@{
      parent,
      middle-flake,
      finalMarker,
      ...
    }:
    let
      lib = parent.lib.caisson.mkLib {
        dependencies = parent.lib.caisson.pins.flake inputs;
        root = parent.lib.caisson.roots.flake inputs ./.;
        defaultEcosystemSrc = dependencies: { nixpkgs-lib = dependencies.nixpkgs; };
        name = "final-consumer";
        projects = dependencies: {
          caisson = dependencies.parent;
          middle-chain = dependencies.middle-flake;
        };
      };
    in
    lib.caisson.flake-parts.mkTopConfiguration {
      configModule = lib.caisson.flake-parts.mkModule ./configs/flake-parts/final-consumer;
    };
}
