# SPDX-License-Identifier: MIT
{
  description = "Integration test: package configs declared on mkLib and built by the nixpkgs integration";

  inputs = {
    deps.url = "path:../../../eval-data-dirs/flake-pins/dev-dependencies";

    parent.url = "path:../../..";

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
        name = "nixpkgs-pkg-sets";
        systems = [ "x86_64-linux" ];
        projects = dependencies: {
          caisson = dependencies.parent;
        };
        defaultEcosystemSrc = dependencies: { nixpkgs-lib = dependencies.nixpkgs; };
        conventions = core.conventions;
        # The package configs: `default` takes the default selections,
        # `unfree` selects the registered nixpkgsConfig module as well.
        pkgSets = lib: {
          default = lib.caisson.nixpkgs.mkConfiguration { };
          unfree = lib.caisson.nixpkgs.mkConfiguration {
            configModule = { };
            moduleImports = lib: [ lib.caisson.modules.nixpkgsConfig.unfree ];
          };
        };
      };
    in
    lib.caisson.flake-parts.mkTopConfiguration {
      configModule = lib.caisson.flake-parts.mkModule ./configs/flake-parts/nixpkgs-pkg-sets;
    };
}
