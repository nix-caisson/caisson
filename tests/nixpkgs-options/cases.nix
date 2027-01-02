# SPDX-License-Identifier: MIT
#
# The cases of the `nixpkgs-options` check, which
# tests/deferred-errors/check.sh runs: a configuration of each
# integration that hands its evaluator the package set caisson
# selects, with a module that defines a `nixpkgs` option that
# configures a package set. Each must fail with the refusal of
# `lib.caisson.integrations.nixpkgsOptionsRefusalModule`, whose line
# for the option names the option and the inline module of the
# configuration.
#
# `lib` is caisson's composed library, and `sources` holds the
# store paths of the pinned nixpkgs, nix-darwin, system-manager and
# the userborn it pins, home-manager, and nixvim. The cases compose
# caisson with those as dependencies, for x86_64-linux and
# aarch64-darwin, each with nixpkgs for that system as its package
# set.
#
# Each case is `{ value; message; }`: forcing `value` must fail, and the
# error must contain `message` as written.
{ lib, sources }:
let
  systems = [
    "x86_64-linux"
    "aarch64-darwin"
  ];

  upstreamLib = lib.caisson-core.mkLib {
    dependencies = lib.caisson-core.libManifest.dependencies // {
      inherit (sources)
        nixpkgs
        nix-darwin
        home-manager
        nixvim
        ;
      system-manager = {
        outPath = sources.system-manager;
        inputs.userborn.outPath = sources.userborn;
      };
    };
    inherit systems;
    defaultEcosystemSrc = dependencies: { nixos = dependencies.nixpkgs; };
    pkgSets = _lib: {
      default =
        { name, parent }:
        {
          _type = "caisson-manifest";
          type = "nixpkgs";
          inherit name parent;
          children.nixpkgs = lib.genAttrs systems (system: {
            _type = "caisson-manifest";
            type = "nixpkgs";
            name = system;
            value = import sources.nixpkgs { inherit system; };
          });
        };
    };
    modules = lib: lib.caisson-core.mkModules ../../modules;
    libOverlays = lib: lib.caisson-core.mkLibOverlays ../../lib-overlays;
  };

  # The evaluation result for `system` of the top configuration that
  # the integration `integration` of upstreamLib makes from `module`.
  resultOf =
    integration: system: module:
    (upstreamLib.caisson-core.finalizeTop (
      upstreamLib.caisson.${integration}.mkConfiguration { configModule = module; }
    )).${system}.value;

  nixos =
    module:
    (resultOf "nixos" "x86_64-linux" {
      imports = [ module ];
      boot.loader.grub.enable = false;
      fileSystems."/" = {
        device = "none";
        fsType = "tmpfs";
      };
      system.stateVersion = "25.05";
    }).config.system.stateVersion;

  darwin =
    module:
    (resultOf "nix-darwin" "aarch64-darwin" {
      imports = [ module ];
      system.stateVersion = 6;
    }).config.system.stateVersion;

  systemManager =
    module:
    (resultOf "system-manager" "x86_64-linux" {
      imports = [ module ];
      system-manager.allowAnyDistro = true;
    }).config.system-manager.allowAnyDistro;

  homeManager =
    module:
    (resultOf "home-manager" "x86_64-linux" {
      imports = [ module ];
      home.username = "probe";
      home.homeDirectory = "/home/probe";
      home.stateVersion = "25.05";
    }).config.home.stateVersion;

  nixvim =
    module:
    (resultOf "nixvim" "x86_64-linux" {
      imports = [ module ];
    }).config.build.package.drvPath;

  overlay = _final: _prev: { };

  # The line of the refusal for the option `option` of a top
  # configuration of the type `type`.
  refusalOf =
    type: option: "- `nixpkgs.${option}`, in the inline module of the ${type} top configuration";
in
{
  nixosHostPlatform = {
    value = nixos { nixpkgs.hostPlatform = "x86_64-linux"; };
    message = refusalOf "nixos" "hostPlatform";
  };
  nixosForcedHostPlatform = {
    value = nixos { nixpkgs.hostPlatform = lib.mkForce "aarch64-linux"; };
    message = refusalOf "nixos" "hostPlatform";
  };
  nixosOverlays = {
    value = nixos { nixpkgs.overlays = [ overlay ]; };
    message = refusalOf "nixos" "overlays";
  };

  darwinHostPlatform = {
    value = darwin { nixpkgs.hostPlatform = "aarch64-darwin"; };
    message = refusalOf "nix-darwin" "hostPlatform";
  };
  darwinForcedHostPlatform = {
    value = darwin { nixpkgs.hostPlatform = lib.mkForce "x86_64-darwin"; };
    message = refusalOf "nix-darwin" "hostPlatform";
  };
  darwinOverlays = {
    value = darwin { nixpkgs.overlays = [ overlay ]; };
    message = refusalOf "nix-darwin" "overlays";
  };

  systemManagerHostPlatform = {
    value = systemManager { nixpkgs.hostPlatform = "x86_64-linux"; };
    message = refusalOf "system-manager" "hostPlatform";
  };
  systemManagerForcedHostPlatform = {
    value = systemManager { nixpkgs.hostPlatform = lib.mkForce "aarch64-linux"; };
    message = refusalOf "system-manager" "hostPlatform";
  };
  systemManagerOverlays = {
    value = systemManager { nixpkgs.overlays = [ overlay ]; };
    message = refusalOf "system-manager" "overlays";
  };

  # home-manager declares `nixpkgs.config` and `nixpkgs.overlays` in
  # place of its nixpkgs module, and no platform.
  homeManagerConfig = {
    value = homeManager { nixpkgs.config.allowUnfree = true; };
    message = refusalOf "home-manager" "config";
  };
  homeManagerForcedConfig = {
    value = homeManager { nixpkgs.config = lib.mkForce { allowUnfree = true; }; };
    message = refusalOf "home-manager" "config";
  };
  homeManagerOverlays = {
    value = homeManager { nixpkgs.overlays = [ overlay ]; };
    message = refusalOf "home-manager" "overlays";
  };

  nixvimHostPlatform = {
    value = nixvim { nixpkgs.hostPlatform = "x86_64-linux"; };
    message = refusalOf "nixvim" "hostPlatform";
  };
  nixvimForcedHostPlatform = {
    value = nixvim { nixpkgs.hostPlatform = lib.mkForce "aarch64-linux"; };
    message = refusalOf "nixvim" "hostPlatform";
  };
  nixvimOverlays = {
    value = nixvim { nixpkgs.overlays = [ overlay ]; };
    message = refusalOf "nixvim" "overlays";
  };
}
