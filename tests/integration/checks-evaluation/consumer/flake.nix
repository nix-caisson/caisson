# SPDX-License-Identifier: MIT
{
  description = "Integration test: a consumer of a project whose checks configuration adds dependencies";

  inputs = {
    deps.url = "path:../../../../eval-data-dirs/flake-pins/dev-dependencies";

    parent.url = "path:../../../..";
    producer.url = "path:../producer";

    nixpkgs.follows = "deps/nixpkgs";
    flake-parts.follows = "deps/flake-parts";
  };

  outputs =
    inputs@{ parent, producer, ... }:
    let
      core = parent.lib.caisson;
      lib = core.mkLib {
        inherit (core.pins.flake inputs) dependencies root;
        name = "consumer";
        systems = [ "x86_64-linux" ];
        defaultEcosystemSrc = dependencies: { nixpkgs-lib = dependencies.nixpkgs; };
        projects = dependencies: {
          caisson = dependencies.parent;
          inherit (dependencies) producer;
        };
        inherit (core.conventions ./.) configs;
      };
    in
    lib.caisson.flake-parts.mkTopConfiguration { };
}
