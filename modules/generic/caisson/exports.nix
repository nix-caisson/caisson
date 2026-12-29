# SPDX-License-Identifier: MIT
#
# What the selectors chose: a caisson top returns it, the flake-parts
# integration copies it into the flake outputs, and a configuration
# exports its `configurations` to its parent. Each part is defined by
# the module that declares its selector. The registry parts hold what
# the selectors of this configuration chose, and nothing of what its
# child configurations export.
{ lib, ... }:
let
  types = import ./types.nix { inherit lib; };
in
{
  options.caisson.exports = {

    libOverlays = lib.mkOption {
      type = types.libOverlays;
      description = "The registered library overlays `caisson.libOverlays.exported` selected.";
    };

    # The modules of a class are a lazy attribute set: listing them
    # reads none of them, so a module that throws when it is read fails
    # only what reads it.
    modules = lib.mkOption {
      type = lib.types.attrsOf (lib.types.lazyAttrsOf lib.types.deferredModule);
      description = "Per class, the registered modules `caisson.modules.<class>.exported` selected.";
    };

    configurations = lib.mkOption {
      type = lib.types.listOf lib.types.raw;
      internal = true;
      description = ''
        The configurations nested in this configuration, at any depth,
        that this configuration exports to its parent: for each, its manifest and its path
        from here, a list of `{ type, name }` segments. A caisson top names
        them from their paths and publishes each in
        `configurations.<integration>.<name>`, and in the compatibility
        output that its integration's upstream mapping names.
      '';
    };

    pkgOverlays = lib.mkOption {
      type = types.pkgOverlays;
      description = "The registered package overlays `caisson.pkgOverlays.exported` selected.";
    };

    evalDataDirs = lib.mkOption {
      type = types.dataDirs;
      description = "Per kind, the registered eval data directories `caisson.evalDataDirs.exported` selected.";
    };

    sourceDirs = lib.mkOption {
      type = types.dataDirs;
      description = "Per kind, the registered source directories `caisson.sourceDirs.exported` selected.";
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
