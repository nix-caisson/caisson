# SPDX-License-Identifier: MIT
#
# `conventions root`: the arguments of a `mkLib` call that the caisson
# layout settles for the tree at `root`, each the function a call site
# written by hand gives.
#
#   modules      lib: lib.caisson-core.mkModules (root + "/modules")
#   configs      lib: lib.caisson-core.mkModules (root + "/configs")
#   libOverlays  lib: lib.caisson-core.mkLibOverlays (root + "/lib-overlays")
#   pkgOverlays  lib: lib.caisson-core.mkPkgOverlays (root + "/pkg-overlays")
#   evalDataDirs lib: lib.caisson-core.mkEvalDataDirs (root + "/eval-data-dirs")
#   sourceDirs   lib: lib.caisson-core.mkSourceDirs (root + "/source-dirs")
#   pkgSets      lib: lib.caisson.nixpkgs.mkConfigurations { }
#
# `modules`, `configs`, `libOverlays`, `pkgOverlays`, `evalDataDirs`,
# and `sourceDirs` are the `defaultDirs root` of caisson-core.
# `pkgSets` gives a package config for each configuration registered
# under configs/nixpkgs/<name>. Where that directory registers nothing,
# it gives the empty set, and `lib.caisson.mkLib` then gives the
# package config `default`. Every name is present whatever `root`
# holds.
#
# A caisson top names its projects in the `mkLib` call. Whether a
# dependency is a caisson project is a fact of the dependency, which
# only evaluating it would show.
#
# It takes the `defaultDirs` of caisson-core and no library, so a
# caisson top calls it before any library exists.
defaultDirs: root:
defaultDirs root
// {
  pkgSets = lib: lib.caisson.nixpkgs.mkConfigurations { };
}
