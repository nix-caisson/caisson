# SPDX-License-Identifier: MIT
#
# The producer's flake: its package set applies the default entry it registers,
# and its exports hold what it registers itself and nothing caisson
# contributed through `projects`.
{ ... }:
{
  inputs,
  lib,
  self,
  ...
}:
{
  systems = [ "x86_64-linux" ];

  perSystem =
    { pkgs, system, ... }:
    {
      checks.pkg-overlays-registry-producer =
        let
          # A consumer that is not caisson: the plain overlay applies the
          # entries its entry imports.
          plain = import inputs.nixpkgs {
            inherit system;
            overlays = [ self.overlays.default ];
          };
        in
        # The default selection: the default entry and its import, once.
        assert pkgs.producerDefault == "ok";
        assert pkgs.sharedApplied == 1;
        assert !(pkgs ? producerExtra);
        assert pkgs.producerCore == "ok";
        # The registry is exported as registered, local entries only.
        assert
          builtins.attrNames self.lib.caisson-core.evalManifest.outputs.exports.pkgOverlays == [
            "core"
            "default"
            "extra"
            "shared"
          ];
        assert self.lib.caisson-core.evalManifest.outputs.exports.pkgOverlays.default.key == "default";
        assert
          builtins.attrNames self.overlays == [
            "core"
            "default"
            "extra"
            "shared"
          ];
        assert plain.producerDefault == "ok";
        assert plain.sharedApplied == 1;
        # Modules and lib overlays caisson contributed through
        # `projects` (`caisson/<name>`) are not exported by default;
        # those registered here are.
        assert
          builtins.attrNames self.modules.generic == [
            "named"
            "unnamed"
          ];
        assert !(lib.any (lib.hasInfix "/") (builtins.attrNames (self.modules.flake or { })));
        assert self.lib.caisson-core.evalManifest.outputs.exports.libOverlays == { };
        pkgs.runCommand "pkg-overlays-registry-producer" { } "touch $out";
    };
}
