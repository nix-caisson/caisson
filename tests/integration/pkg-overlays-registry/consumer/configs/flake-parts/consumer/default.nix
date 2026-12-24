# SPDX-License-Identifier: MIT
#
# The consumer's flake: package sets draw on its registry and on the
# producer registry, and the exports keep what the consumer registers
# itself plus what its selectors name.
{ ... }:
{
  inputs,
  lib,
  self,
  ...
}:
let
  local = lib.filterAttrs (name: _: !(lib.hasInfix "/" name));
in
{
  systems = [ "x86_64-linux" ];

  caisson = {
    # A project's entry leaves when a selector names it.
    pkgOverlays.exported = registry: local registry // { inherit (registry) "producer/extra"; };
    modules.generic.exported = modules: local modules // { inherit (modules) "producer/named"; };
  };

  perSystem =
    { pkgs, pkgSets, ... }:
    {
      checks.pkg-overlays-registry-consumer =
        # The default selection: both defaults, the shared entry once,
        # and the extra entry only where a set names it.
        assert pkgs.consumerDefault == "ok";
        assert pkgs.producerDefault == "ok";
        assert pkgs.sharedApplied == 1;
        assert !(pkgs ? producerExtra);
        assert pkgSets.withExtra.producerExtra;
        assert !(pkgSets.withExtra ? producerDefault);
        # The core entry applies whatever a package config selects.
        assert pkgs.producerCore == "ok";
        assert pkgSets.withExtra.producerCore == "ok";
        # `extraOverlays` adds to the default selection, which
        # `overlays` replaces.
        assert pkgSets.withAdded.producerExtra;
        assert pkgSets.withAdded.producerDefault == "ok";
        assert pkgSets.withAdded.consumerDefault == "ok";
        assert pkgSets.withAdded.sharedApplied == 1;
        # Exports: what the consumer registers itself, and the project
        # entries a selector names; no other producer entry.
        assert
          builtins.attrNames self.lib.caisson-core.evalManifest.outputs.exports.pkgOverlays == [
            "default"
            "producer/extra"
          ];
        assert
          builtins.attrNames self.overlays == [
            "default"
            "producer/extra"
          ];
        assert builtins.attrNames self.modules.generic == [ "producer/named" ];
        assert self.lib.caisson-core.evalManifest.outputs.exports.libOverlays == { };
        pkgs.runCommand "pkg-overlays-registry-consumer" { } "touch $out";
    };
}
