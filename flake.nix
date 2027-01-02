# SPDX-License-Identifier: MIT
#
# The flake-parts top configuration of caisson: the flake-parts configuration
# in configs/flake-parts/caisson, which imports the registry selectors
# of caisson (configs/structural/caisson/exports.nix) and declares the
# configuration that holds the checks (configs/flake-parts/checks).
# default.nix is the structural top configuration with the same selectors,
# for a reader that is not a flake.
{

  description = "The foundation framework for composable Nix";

  inputs = {
    # The composition machinery: mkLib, the module registry and the
    # manifest under `caisson-core`.
    caisson-core.url = "github:nix-caisson/caisson-core";
    # nixpkgs' lib alone (the lib directory published as a
    # repository), the source of the nixpkgs-lib part of the
    # composition of caisson itself.
    nixpkgs-lib.url = "github:nix-community/nixpkgs.lib";
    # flake-parts, the source of the flake evaluation of this top
    # configuration. The flake-parts integration calls it with the composed library, so
    # the nixpkgs-lib input of flake-parts only serves this pin's lock.
    flake-parts.url = "github:hercules-ci/flake-parts";
    flake-parts.inputs.nixpkgs-lib.follows = "nixpkgs-lib";
  };

  outputs =
    inputs@{ caisson-core, ... }:
    let

      core = caisson-core.lib.caisson-core;

      # The pin readers, the root readers and `conventions` live in this
      # repository and are imported by path: no library exists yet at this
      # point.
      pins = import ./lib-overlays/framework/pins;
      roots = import ./lib-overlays/framework/roots.nix;

      lib = core.mkLib {
        # The flake pin reader: the inputs as the pinned dependencies.
        dependencies = pins.flake inputs;
        # The root at this directory, with its revision from
        # `inputs.self`.
        root = roots.flake inputs ./.;
        name = "caisson";
        systems = import ./systems.nix;
        # The registries filled from modules, configs, lib-overlays and
        # eval-data-dirs under the root's path.
        conventions = import ./lib-overlays/framework/conventions.nix core.defaultDirs;
      };

    in
    # The configuration registered under the name the composition
    # declares, configs/flake-parts/caisson.
    lib.caisson.flake-parts.mkTopConfiguration { };

}
