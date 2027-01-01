# SPDX-License-Identifier: MIT
#
# What caisson exports: every registered lib overlay, which the
# default selector of `caisson.libOverlays.exported` gives, the
# modules listed below, and none of the eval data directories, which
# hold the pins that only the checks of caisson use. The flake-parts
# top configuration and the structural top configuration each import this module,
# since the registry selectors of the top configuration decide what a project
# exports.
{

  caisson = {

    # Every registered module exports as-is, the `core` of each class
    # among them: a consumer's composition then carries `caisson/core`
    # in that class, which its integration forces like any `core`.
    modules = {
      flake.exported = modules: {
        inherit (modules)
          core
          default
          nixpkgs
          ;
      };
      structural.exported = modules: { inherit (modules) core; };
    };

    evalDataDirs.exported = _: { };

  };

}
