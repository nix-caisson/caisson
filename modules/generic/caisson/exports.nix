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
      description = ''
        This option holds the registered library overlays that
        [`caisson.libOverlays.exported`](#caissonliboverlaysexported)
        selected. caisson defines it, and a caisson top returns it.
      '';
    };

    # The modules of a class are a lazy attribute set: listing them
    # reads none of them, so a module that throws when it is read fails
    # only what reads it.
    modules = lib.mkOption {
      type = lib.types.attrsOf (lib.types.lazyAttrsOf lib.types.deferredModule);
      description = ''
        This option holds the registered modules that the
        [`caisson.modules`](#caissonmodules) selectors chose, by class.
        caisson defines it, and a caisson top returns it.
      '';
    };

    configurations = lib.mkOption {
      type = lib.types.listOf lib.types.raw;
      internal = true;
      description = ''
        The configurations nested in this configuration, however deep,
        that this configuration exports to its parent: for each, its manifest and its path
        from here, a list of `{ type, name }` segments. A caisson top names
        them from their paths and publishes each in
        `configurations.<integration>.<name>`, and in the compatibility
        output that its integration's upstream mapping names.
      '';
    };

    pkgOverlays = lib.mkOption {
      type = types.pkgOverlays;
      description = ''
        This option holds the registered package overlays that
        [`caisson.pkgOverlays.exported`](#caissonpkgoverlaysexported)
        selected. caisson defines it, and a caisson top returns it.
      '';
    };

    evalDataDirs = lib.mkOption {
      type = types.dataDirs;
      description = ''
        This option holds the registered eval data directories that
        [`caisson.evalDataDirs.exported`](#caissonevaldatadirsexported)
        selected, by kind. caisson defines it, and a caisson top returns
        it.
      '';
    };

    sourceDirs = lib.mkOption {
      type = types.dataDirs;
      description = ''
        This option holds the registered source directories that
        [`caisson.sourceDirs.exported`](#caissonsourcedirsexported)
        selected, by kind. caisson defines it, and a caisson top returns
        it.
      '';
    };

    checks = lib.mkOption {
      type = lib.types.lazyAttrsOf (lib.types.lazyAttrsOf lib.types.package);
      description = ''
        This option holds the checks gathered from this configuration
        and from the configurations nested in it that
        [`caisson.exportedChecks`](#caissonexportedchecks) selected, by
        system and then name. caisson defines it. A configuration
        exports none of them to its parent: the caisson top gathers the
        checks of the configurations nested in it from their manifests,
        other than a package config, a deferred configuration, or a
        configuration nested in a deferred configuration.
      '';
    };

  };
}
