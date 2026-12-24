# SPDX-License-Identifier: MIT
#
# A home-manager module with which a home-manager configuration detects
# drift when it is activated. The home-manager configuration is nested
# in a configuration that has an activation, such as a NixOS,
# nix-darwin, or system-manager configuration.
#
# The user can activate such a home-manager configuration by hand,
# with `home-manager switch`, built from the source the user has
# checked out. That source can describe a different version of the
# configuration above than the version that is applied. The configuration
# above records what it applied in a marker (the module
# `activation-marker` of its class). A step of the activation of the
# home-manager configuration compares that marker with the identity of
# the configuration above as the home-manager configuration was built
# for it, and prints a warning when they differ or when the marker is
# missing. The step does not stop the activation. When the
# configuration above activates the home-manager configuration, its
# marker belongs to the generation being activated, and the step prints
# nothing.
#
# When the NixOS configuration installs the packages of the
# home-manager configuration (`caisson.useUserPackages`), the marker of
# the NixOS configuration also records the digest of the `home.path` it
# installed, and the step warns when it differs from the `home.path` of
# this home-manager configuration. A `home-manager switch` built from a
# newer source than the applied NixOS configuration then warns that the
# packages are those the NixOS configuration applied.
#
# The check is `lib.caisson.integrations.driftCheckOf`, the same check
# every configuration with an activation runs against the nearest
# configuration above it that has one. A home-manager configuration
# with no such configuration above it has nothing to check, and the
# module then defines no step.
#
# caisson's `default` home-manager module imports this module.
{ ... }:
{
  config,
  lib,
  pkgs,
  ...
}:
let
  check = lib.caisson.integrations.driftCheckOf {
    jq = lib.getExe' pkgs.jq "jq";
    optionText = "`caisson.drift.warn`";
    # The profiles of this home-manager configuration that the NixOS
    # configuration above sets, read from the profile adapter of the
    # home-manager integration over these evaluated options.
    profiles = lib.caisson.integrations.profilesSetBySystemConfiguration (
      lib.caisson.evalManifest // { value = { inherit config; }; }
    );
  } lib.caisson.evalManifest;
in
{
  options.caisson.drift.warn = lib.mkOption {
    type = lib.types.bool;
    default = true;
    description = ''
      Whether the activation of this home-manager configuration prints
      a warning when the home-manager configuration was built for a
      version of the configuration above it that differs from the
      version that is applied.

      The configuration above, such as a NixOS configuration, records what it
      applied in a marker file. The activation of this home-manager
      configuration compares the marker with the configuration above as
      it is in the source this home-manager configuration was built
      from. The comparison leaves out the configurations nested in the
      configuration above, so a change to a home-manager
      configuration does not cause a warning.

      A home-manager configuration that sets `caisson.useUserPackages`
      has its packages installed by the NixOS configuration. The marker
      of the NixOS configuration also records the digest of the
      `home.path` it installed,
      and the activation of the home-manager configuration warns when
      the `home.path` of the home-manager configuration differs from it.
    '';
  };

  config = lib.mkIf (config.caisson.drift.warn && check != "") {
    home.activation.caissonDrift = lib.hm.dag.entryBefore [ "writeBoundary" ] check;
  };
}
