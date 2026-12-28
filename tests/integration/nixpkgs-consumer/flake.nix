# SPDX-License-Identifier: MIT
{
  description = "Integration test: typical consumer of the nixpkgs flake module";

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
    inputs@{ self, parent, ... }:
    let
      lib = parent.lib.caisson.mkLib {
        dependencies = parent.lib.caisson.pins.flake inputs;
        root = parent.lib.caisson.roots.flake self ./.;
        # The name this flake holds: its package scope lands at
        # `pkgs.nixpkgs-consumer` because of this declaration.
        name = "nixpkgs-consumer";
        systems = [ "x86_64-linux" ];
        defaultEcosystemSrc = dependencies: { nixpkgs-lib = dependencies.nixpkgs; };
        projects = dependencies: {
          caisson = dependencies.parent;
        };
        conventions = parent.lib.caisson.conventions;
        # `default` finds its module by name, configs/nixpkgs/default;
        # `slim` is given no module and applies the default selection
        # alone; `explicit` names the `default` configuration as its
        # module.
        pkgSets = lib: {
          default = lib.caisson.nixpkgs.mkConfiguration { };
          slim = lib.caisson.nixpkgs.mkConfiguration { configModule = { }; };
          explicit = lib.caisson.nixpkgs.mkConfiguration {
            configModule = lib.caisson.configs.nixpkgs.default;
          };
        };
      };
    in
    lib.caisson.flake-parts.mkTopConfiguration {
      # The default default applies caisson/default, which imports the
      # nixpkgs machinery, so the machinery comes from the `projects`
      # entry `caisson`.
      configModule = lib.caisson.flake-parts.mkModule ./configs/flake-parts/nixpkgs-consumer;
    };
}
