# SPDX-License-Identifier: MIT
#
# Reads the package configs mkLib recorded and checks the sets the
# nixpkgs integration built: the same derivations as nixpkgs'
# `import nixpkgs { system; }`, variants included, the registered
# overlay and config module applied where selected, and each set
# holding its manifest in `pkgs.lib`.
{ ... }:
{
  inputs,
  lib,
  ...
}:
{
  systems = [ "x86_64-linux" ];

  perSystem =
    { system, ... }:
    let
      configs = lib.caisson.nixpkgs.pkgSets;
      setOf = config: config.children.nixpkgs.${system}.value;
      pkgs = setOf configs.default;
      unfree = setOf configs.unfree;
      upstream = import inputs.nixpkgs { inherit system; };
      same = path: (lib.getAttrFromPath path pkgs).drvPath == (lib.getAttrFromPath path upstream).drvPath;
      pkgsManifest = pkgs.lib.caisson.pkgsManifest;
      # The package config as the legacy readers take it. A pure
      # evaluation has no current system, so the result is the functor
      # alone and a call that passes no `system` fails. An impure one
      # (`--impure`) has `builtins.currentSystem`, and the result and a
      # call without `system` give the set for that system.
      top = lib.caisson.nixpkgs.mkTopPkgSet configs.default;
      impure = builtins ? currentSystem;
      forCurrent = builtins.tryEval (top { system = builtins.currentSystem; }).hello.drvPath;
      fails = value: !(builtins.tryEval value).success;
      marked = top {
        inherit system;
        overlays = [ (_final: _prev: { topMarker = "ok"; }) ];
      };
      # `localSystem` and `crossSystem`, as `import nixpkgs` takes
      # them. A `localSystem` that elaborates to the platform of
      # `system` gives the set of `system`.
      cross = "aarch64-linux";
      tuned = {
        inherit system;
        gcc.arch = "x86-64-v3";
      };
      sameAsUpstream =
        args: path:
        (lib.getAttrFromPath path (top args)).drvPath
        == (lib.getAttrFromPath path (import inputs.nixpkgs args)).drvPath;
      # The traced set of the same package config, and a package made
      # from it by two further steps.
      traced = configs.default.traced.children.nixpkgs.${system}.value;
      bottom = traced.hello.caissonTrace;
      renamed = (traced.hello.override { }).overrideAttrs (_: {
        pname = "hello-traced";
      });
      chain = lib.caisson.nixpkgs.traceChainOf renamed;
      # A package function given as a functor, as `callPackage` takes.
      fromFunctor = traced.callPackage (lib.setFunctionArgs (args: args.hello) { hello = false; }) { };
    in
    {
      checks.nixpkgs-pkg-sets =
        assert same [ "hello" ];
        assert same [ "curl" ];
        assert same [
          "pkgsStatic"
          "hello"
        ];
        assert same [
          "pkgsCross"
          "aarch64-multiplatform"
          "hello"
        ];
        # A variant that re-enters with a different config.
        assert same [
          "pkgsChecked"
          "hello"
        ];
        assert pkgs ? nixpkgs-pkg-sets && pkgs.nixpkgs-pkg-sets ? sample;
        assert unfree.config.allowUnfree;
        assert !(pkgs.config.allowUnfree or false);
        assert pkgsManifest.name == system;
        assert pkgsManifest.parent.name == "default";
        assert (lib.caisson.manifestOf pkgs).type == "nixpkgs";
        assert configs.default.parent.childless;
        assert !(configs.default.parent ? pkgSets);
        assert configs.default.pkgOverlays == [ "default" ];
        assert (top { inherit system; }).hello.drvPath == pkgs.hello.drvPath;
        assert (top { inherit system; }).lib.caisson.pkgsManifest.name == system;
        assert marked.topMarker == "ok" && marked ? nixpkgs-pkg-sets;
        assert (top { localSystem = system; }).hello.drvPath == pkgs.hello.drvPath;
        assert (top { localSystem = { inherit system; }; }).hello.drvPath == pkgs.hello.drvPath;
        assert sameAsUpstream {
          inherit system;
          crossSystem = cross;
        } [ "hello" ];
        assert sameAsUpstream {
          localSystem = { inherit system; };
          crossSystem = {
            system = cross;
          };
        } [ "hello" ];
        assert sameAsUpstream { localSystem = tuned; } [ "hello" ];
        assert
          (top {
            inherit system;
            crossSystem = system;
          }).hello.drvPath == pkgs.hello.drvPath;
        assert
          (top {
            inherit system;
            crossSystem = cross;
            overlays = [ (_final: _prev: { topMarker = "ok"; }) ];
          }).topMarker == "ok";
        assert
          (top {
            inherit system;
            crossSystem = cross;
          })
            ? nixpkgs-pkg-sets;
        assert fails
          (top {
            inherit system;
            localSystem = system;
          }).hello.drvPath;
        assert fails (top { system = "riscv64-linux"; }).hello.drvPath;
        assert fails
          (top {
            inherit system;
            config.allowUnfree = true;
          }).hello.drvPath;
        assert
          if impure then
            builtins.tryEval (top { }).hello.drvPath == forCurrent
            && builtins.tryEval top.hello.drvPath == forCurrent
          else
            fails (top { }).hello.drvPath && !(top ? hello);
        # A traced package is the same derivation, and records how it
        # was made. The set that is not traced records nothing.
        assert traced.hello.drvPath == pkgs.hello.drvPath;
        assert !(pkgs.hello ? caissonTrace);
        assert bottom.step == "callPackage" && bottom.from == null;
        assert lib.hasSuffix "/hello/package.nix" bottom.file;
        assert builtins.elem "stdenv" bottom.resolved;
        assert
          bottom.set == {
            config = "default";
            inherit system;
          };
        assert
          builtins.map (step: step.step) chain == [
            "overrideAttrs"
            "override"
            "callPackage"
          ];
        assert (builtins.elemAt chain 2).drvPath == pkgs.hello.drvPath;
        assert (builtins.elemAt chain 1).from == pkgs.hello.drvPath;
        assert
          renamed.drvPath == ((pkgs.hello.override { }).overrideAttrs (_: {
            pname = "hello-traced";
          })).drvPath;
        assert lib.caisson.nixpkgs.traceChainOf pkgs.hello == null;
        assert fromFunctor.caissonTrace.resolved == [ "hello" ];
        pkgs.runCommand "nixpkgs-pkg-sets" { } "touch $out";
    };
}
