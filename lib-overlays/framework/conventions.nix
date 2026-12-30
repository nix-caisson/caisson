# SPDX-License-Identifier: MIT
#
# `conventions path`: the arguments of a `mkLib` call that the caisson
# layout settles for the tree at `path`, each the function a call site
# written by hand gives.
#
#   modules      lib: lib.caisson-core.mkModules (path + "/modules")
#   configs      lib: lib.caisson-core.mkModules (path + "/configs")
#   libOverlays  lib: lib.caisson-core.mkLibOverlays (path + "/lib-overlays")
#   pkgOverlays  lib: lib.caisson-core.mkPkgOverlays (path + "/pkg-overlays")
#   evalDataDirs lib: lib.caisson-core.mkEvalDataDirs (path + "/eval-data-dirs")
#   sourceDirs   lib: lib.caisson-core.mkSourceDirs (path + "/source-dirs")
#   pkgSets      lib: lib.caisson.nixpkgs.mkConfigurations { }
#   packages     packagesFromDirectory (path + "/packages")
#
# `modules`, `configs`, `libOverlays`, `pkgOverlays`, `evalDataDirs`,
# and `sourceDirs` are the `defaultDirs path` of caisson-core.
# `pkgSets` gives a package config for each configuration registered
# under configs/nixpkgs/<name>. Where that directory registers nothing,
# or the library composes no nixpkgs integration, it gives the empty
# set, and `lib.caisson.mkLib` then gives the package config `default`
# where the library can build one. `packages` is the registry that
# `packagesFromDirectory` (packages.nix) reads from packages/: one
# directory per package, named after its attribute path, holding its
# package.nix. A project that shards the directory replaces the field
# with `packagesFromShardedDirectory`. Every name is present whatever
# `path` holds.
#
# `lib.caisson.mkLib` takes it as `conventions` where a call gives a
# root with a path and leaves `conventions` out. `mkLib` calls it with
# the `path` of the root, and each registry argument the call leaves
# out takes the field of the same name.
#
# A caisson top names its projects in the `mkLib` call. Whether a
# dependency is a caisson project is a fact of the dependency, which
# only evaluating it would show.
#
# It takes the `defaultDirs` of caisson-core and no library, so a
# caisson top reads it before any library exists.
defaultDirs: path:
defaultDirs path
// {
  packages = (builtins.import ./packages.nix).packagesFromDirectory (path + "/packages");
  pkgSets =
    lib: if (lib.caisson or { }) ? nixpkgs then lib.caisson.nixpkgs.mkConfigurations { } else { };
}
