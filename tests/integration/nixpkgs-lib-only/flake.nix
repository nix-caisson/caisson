# SPDX-License-Identifier: MIT
{
  description = "Integration test: a package set built on a library source that holds only nixpkgs' lib directory";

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
        name = "nixpkgs-lib-only";
        systems = [ "x86_64-linux" ];
        projects = dependencies: {
          caisson = dependencies.parent;
        };
        # The library comes from a copy of the `lib` directory alone,
        # laid out as the nixpkgs.lib mirror is. The package set comes
        # from the full checkout, pinned as `nixpkgs`.
        defaultEcosystemSrc = dependencies: {
          nixpkgs-lib = builtins.path {
            path = "${dependencies.nixpkgs}/lib";
            name = "nixpkgs-lib-only";
          };
        };
        conventions = core.conventions;
        pkgSets = lib: { default = lib.caisson.nixpkgs.mkConfiguration { }; };
      };
    in
    lib.caisson.flake-parts.mkTopConfiguration {
      configModule = lib.caisson.flake-parts.mkModule ./configs/flake-parts/nixpkgs-lib-only;
    };
}
