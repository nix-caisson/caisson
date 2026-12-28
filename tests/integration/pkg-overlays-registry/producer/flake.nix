# SPDX-License-Identifier: MIT
{
  description = "Integration test: a project that registers package overlays";

  inputs = {
    deps.url = "path:../../../../eval-data-dirs/flake-pins/dev-dependencies";

    parent.url = "path:../../../..";

    nixpkgs.follows = "deps/nixpkgs";
    flake-parts.follows = "deps/flake-parts";
  };

  outputs =
    inputs@{ self, parent, ... }:
    let
      core = parent.lib.caisson;
      lib = core.mkLib {
        dependencies = core.pins.flake inputs;
        root = core.roots.flake self ./.;
        name = "producer";
        systems = [ "x86_64-linux" ];
        defaultEcosystemSrc = dependencies: { nixpkgs-lib = dependencies.nixpkgs; };
        projects = dependencies: {
          caisson = dependencies.parent;
        };
        conventions = core.conventions;
      };
    in
    lib.caisson.flake-parts.mkTopConfiguration {
      configModule = lib.caisson.configs.flake-parts.producer;
    };
}
