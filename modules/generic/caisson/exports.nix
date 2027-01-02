# SPDX-License-Identifier: MIT
#
# What the selectors chose. A structural top configuration returns the
# registry parts, the flake-parts integration publishes some of them in
# the flake outputs (modules/flake/core/caisson/exports.nix and
# modules/flake/nixpkgs/caisson/default.nix), and a configuration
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
        selected. caisson defines it. A structural top configuration returns
        it as `libOverlays`. A flake-parts top configuration has it only in
        its manifest, which is in its `lib` output and its
        `caisson.manifest` output. A top configuration of another integration
        returns the evaluated configuration, which holds it as this
        option.
      '';
    };

    # The classes and the modules of each class are lazy attribute sets:
    # taking the modules of one class forces neither the export settings
    # of another class nor any module, so a module that throws when it is
    # forced fails only what forces it.
    modules = lib.mkOption {
      type = lib.types.lazyAttrsOf (lib.types.lazyAttrsOf lib.types.deferredModule);
      description = ''
        This option holds the registered modules that the
        [`caisson.modules`](#caissonmodules) selectors chose, by class.
        caisson defines it. A structural top configuration returns it as
        `modules`. A flake-parts top configuration publishes what
        [`caisson.flakeOutputs.modules`](#caissonflakeoutputsmodules)
        selects of it in its `modules` output. A top configuration of another
        integration returns the evaluated configuration, which holds it
        as this option.
      '';
    };

    configurations = lib.mkOption {
      type = lib.types.listOf lib.types.raw;
      internal = true;
      description = ''
        The configurations nested in this configuration, however deep,
        that this configuration exports to its parent: for each, its manifest and its path
        from here, a list of `{ type, name }` segments. A top configuration names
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
        selected. caisson defines it. A structural top configuration returns
        it as `pkgOverlays`. A flake-parts top configuration has it in its
        manifest, which is in its `lib` output and its
        `caisson.manifest` output. A flake-parts top configuration that
        imports the `flake` module `caisson/nixpkgs` also publishes each
        entry as a plain overlay in its `overlays` output. A top configuration
        of another integration returns the evaluated configuration,
        which holds it as this option.
      '';
    };

    evalDataDirs = lib.mkOption {
      type = types.dataDirs;
      description = ''
        This option holds the registered eval data directories that
        [`caisson.evalDataDirs.exported`](#caissonevaldatadirsexported)
        selected, by kind. caisson defines it. A structural top configuration
        returns it as `evalDataDirs`. A flake-parts top configuration has it
        only in its manifest, which is in its `lib` output and its
        `caisson.manifest` output. A top configuration of another integration
        returns the evaluated configuration, which holds it as this
        option.
      '';
    };

    sourceDirs = lib.mkOption {
      type = types.dataDirs;
      description = ''
        This option holds the registered source directories that
        [`caisson.sourceDirs.exported`](#caissonsourcedirsexported)
        selected, by kind. caisson defines it. A structural top configuration
        returns it as `sourceDirs`. A flake-parts top configuration has it only
        in its manifest, which is in its `lib` output and its
        `caisson.manifest` output. A top configuration of another integration
        returns the evaluated configuration, which holds it as this
        option.
      '';
    };

    checks = lib.mkOption {
      type = lib.types.lazyAttrsOf (lib.types.lazyAttrsOf lib.types.package);
      description = ''
        This option holds the checks gathered from this configuration
        and from the configurations nested in it that
        [`caisson.exportedChecks`](#caissonexportedchecks) selected, by
        system and then name. caisson defines it. A configuration
        exports none of them to its parent: the top configuration gathers the
        checks of the configurations nested in it from their manifests,
        other than a deferred configuration or a configuration nested in
        a deferred configuration.
      '';
    };

  };
}
