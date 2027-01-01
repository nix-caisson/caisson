# SPDX-License-Identifier: MIT
{
  description = "Integration test middle layer for lib closure behavior";

  inputs = {
    deps.url = "path:../../../../eval-data-dirs/flake-pins/dev-dependencies";

    parent.url = "path:../../../../";

    nixpkgs.follows = "deps/nixpkgs";
    flake-parts.follows = "deps/flake-parts";
  };

  # `middleMarker`, a formal argument of `outputs` alone, is an input of
  # this flake, so the test that calls it gives it through `overrides`,
  # and the dependencies of the library hold it.
  outputs =
    inputs@{ parent, middleMarker, ... }:
    let
      lib = parent.lib.caisson.mkLib {
        dependencies = parent.lib.caisson.pins.flake inputs;
        root = parent.lib.caisson.roots.flake inputs ./.;
        defaultEcosystemSrc = dependencies: { nixpkgs-lib = dependencies.nixpkgs; };

        # The name this flake holds, deliberately not the directory
        # name: the final consumer lists this flake in `projects` under
        # the same string, so the two halves of the chain
        # agree on a name neither derives from a path.
        name = "middle-chain";

        projects = dependencies: {
          caisson = dependencies.parent;
        };

        modules = lib: {
          flake = {
            default = lib.caisson.flake-parts.mkModule ./modules/flake/default;
          };
        };

        libOverlays = coreLib: {
          default = coreLib.caisson.mkLibOverlay ./lib-overlays/default;
        };
      };
    in
    lib.caisson.flake-parts.mkTopConfiguration {
      configModule = lib.caisson.flake-parts.mkModule ./configs/flake-parts/middle-flake;
    };
}
