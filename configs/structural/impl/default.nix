# SPDX-License-Identifier: MIT
#
# What caisson exports: every registered lib overlay, which the
# default selector of `caisson.libOverlays.exported` gives, and the
# modules listed below. The flake-parts caisson top and the structural
# caisson top each declare this configuration as
# `caisson.structural.configurations.impl` and merge in what it
# exports.
{ ... }:
{ ... }:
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

  };

}
