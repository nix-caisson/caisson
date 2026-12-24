# SPDX-License-Identifier: MIT
#
# The module that the `default` modules of the `hjem`, `nvf`, `nixvim`
# and `nemacs` classes import. A configuration of any of these classes
# imports every registered module named `default` unless it passes
# `moduleImports`.
#
# It declares `caisson.drift.warn`. The `activate` of the standalone
# activation of the configuration checks for drift against the
# configurations above it, as the standalone activation of a
# home-manager configuration does: for a hjem configuration, before it
# runs `hjem standalone switch`, and for an nvf, nixvim, or nemacs
# configuration, which is kept in a separate Nix profile, before it
# points the profile at the program (`lib.caisson.integrations.profileOf`).
# The option turns the warning off.
{ ... }:
{ lib, ... }:
{
  options.caisson.drift.warn = lib.mkOption {
    type = lib.types.bool;
    default = true;
    description = ''
      Whether the standalone activation of this configuration prints a
      warning when the configuration was built for a version of a
      configuration above it that differs from the version that is
      applied. A configuration above is a configuration such as a
      home-manager configuration or a NixOS configuration. The
      activation that the configuration above runs when it is activated
      itself checks nothing.
    '';
  };
}
