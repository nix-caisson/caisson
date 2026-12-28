# SPDX-License-Identifier: MIT
{
  description = "Integration test: a consumer of a project's package overlays";

  inputs = {
    deps.url = "path:../../../../eval-data-dirs/flake-pins/dev-dependencies";

    parent.url = "path:../../../..";
    producer.url = "path:../producer";

    nixpkgs.follows = "deps/nixpkgs";
    flake-parts.follows = "deps/flake-parts";
  };

  outputs =
    inputs@{
      self,
      parent,
      producer,
      ...
    }:
    let
      core = parent.lib.caisson;
      lib = core.mkLib {
        dependencies = core.pins.flake inputs;
        root = core.roots.flake self ./.;
        name = "consumer";
        systems = [ "x86_64-linux" ];
        defaultEcosystemSrc = dependencies: { nixpkgs-lib = dependencies.nixpkgs; };
        projects = dependencies: {
          caisson = dependencies.parent;
          inherit (dependencies) producer;
        };
        # pkgSets: a package config per configuration in
        # configs/nixpkgs: `default`, `withExtra` and `withAdded`.
        conventions = core.conventions;
      };
    in
    lib.caisson.flake-parts.mkTopConfiguration {
      configModule = lib.caisson.configs.flake-parts.consumer;
    };
}
