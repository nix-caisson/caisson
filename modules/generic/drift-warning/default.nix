# SPDX-License-Identifier: MIT
#
# The module that the `default` modules of the `nvf`, `nixvim` and
# `nemacs` classes import. A configuration of any of the three classes
# imports every registered module named `default` unless it passes
# `moduleImports`.
#
# It declares `caisson.drift.warn`. The configuration is kept in a
# separate Nix profile, and its `activate` checks for drift against its
# parent configuration, as a home-manager configuration
# does (`lib.caisson.integrations.profileOf`). The option turns the
# warning off.
{ ... }:
{ lib, ... }:
{
  options.caisson.drift.warn = lib.mkOption {
    type = lib.types.bool;
    default = true;
    description = ''
      Whether `activate` of this configuration prints a warning when the
      configuration was built for a version of its parent configuration
      that differs from the version that is applied. The parent is a
      configuration such as a home-manager configuration or a NixOS
      configuration.
    '';
  };
}
