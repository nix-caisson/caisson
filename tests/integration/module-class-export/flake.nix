# SPDX-License-Identifier: MIT
{
  description = "Integration test for generic module class export";

  inputs = {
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

        modules = lib: {
          "test-class" = {
            exported = lib.caisson.mkModule "test-class" (
              { ... }:
              {
                exports.testClass.usable = true;
              }
            );
          };
          "disabled-class" = {
            hidden = lib.caisson.mkModule "disabled-class" (
              { ... }:
              {
                exports.disabledClass.shouldBeHidden = true;
              }
            );
          };
        };
      };
    in
    lib.caisson.flake-parts.mkTopConfiguration {
      configModule = lib.caisson.flake-parts.mkModule ./configs/flake-parts/module-class-export;
    };
}
