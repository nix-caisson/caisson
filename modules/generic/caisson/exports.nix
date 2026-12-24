# SPDX-License-Identifier: MIT
#
# What the selectors chose: a caisson top returns it, the flake-parts
# integration copies it into the flake outputs, and a configuration
# exports it to its parent. Each part is defined by the module that declares its
# selector. A configuration merges the exports of each child
# configuration in as a further definition.
{ lib, ... }:
let
  types = import ./types.nix { inherit lib; };
in
{
  options.caisson.exports = {

    libOverlays = lib.mkOption {
      type = types.libOverlays;
      description = "The registered library overlays `caisson.libOverlays.exported` selected, merged with what the child configurations of this configuration export.";
    };

    modules = lib.mkOption {
      type = lib.types.attrsOf (lib.types.attrsOf lib.types.deferredModule);
      description = "Per class, the registered modules `caisson.modules.<class>.exported` selected, merged with what the child configurations of this configuration export.";
    };

    configurations = lib.mkOption {
      type = lib.types.listOf lib.types.raw;
      internal = true;
      description = ''
        The configurations nested in this configuration, at any depth,
        that this configuration exports to its parent: for each, its manifest and its path
        from here, a list of `{ type, name }` segments. A caisson top names
        them from their paths and publishes each under the output
        attribute set its integration declares.
      '';
    };

    pkgOverlays = lib.mkOption {
      type = types.pkgOverlays;
      description = "The registered package overlays `caisson.pkgOverlays.exported` selected, merged with what the child configurations of this configuration export.";
    };

    checks = lib.mkOption {
      type = lib.types.lazyAttrsOf (lib.types.lazyAttrsOf lib.types.package);
      description = ''
        The checks gathered from this configuration and from the
        configurations nested in this configuration that
        `caisson.exportedChecks` selected, by system and then name. A
        configuration exports none of them to its parent: the caisson top gathers the checks
        of the configurations nested in the caisson top from their
        manifests.
      '';
    };

  };
}
