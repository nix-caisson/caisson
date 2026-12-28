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
    inputs@{ parent, ... }:
    let
      core = parent.lib.caisson;
      lib = core.mkLib {
        inherit (core.pins.flake inputs) dependencies root;
        name = "producer";
        systems = [ "x86_64-linux" ];
        defaultEcosystemSrc = dependencies: { nixpkgs-lib = dependencies.nixpkgs; };
        projects = dependencies: {
          caisson = dependencies.parent;
        };
        inherit (core.conventions ./.)
          pkgOverlays
          modules
          configs
          pkgSets
          ;
      };
    in
    lib.caisson.flake-parts.mkTopConfiguration {
      configModule = lib.caisson.configs.flake-parts.producer;
    };
}
