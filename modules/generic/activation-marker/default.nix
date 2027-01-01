# SPDX-License-Identifier: MIT
#
# A module with which a NixOS, nix-darwin, or system-manager
# configuration records what it applied, so that the configurations
# nested in that configuration can detect drift.
#
# Why
#
# A NixOS configuration activates the configurations nested in the NixOS
# configuration: home-manager configurations, hjem configurations, and the others
# that have an activation. A user can also activate such a
# configuration by hand, built from the source the user has checked
# out, for example with `home-manager switch`. That source can hold a
# different version of the NixOS configuration than the version that is
# applied: the user changed the NixOS configuration and has not switched
# to it yet, or the checkout is older than the applied version. A
# configuration nested in a NixOS configuration uses settings of
# the NixOS configuration, so it was then built for a version that is
# not the version applied on the computer it is activated on.
#
# What the file holds
#
# The module writes `/etc/caisson/marker.json`, with the field
# `identity`: the SHA-256 digest of the store path of the system that
# the childless evaluation of this configuration builds, the
# evaluation without the child configurations. Computing
# the store path evaluates that system and builds nothing, and the
# digest names no store path, so the file depends on nothing. Changing
# a child configuration leaves the identity the same;
# changing anything else about this configuration changes it.
#
# When this configuration sets profiles of a child configuration,
# such as the packages of a home-manager configuration that
# sets `caisson.useUserPackages`, the file also holds `profiles`: for
# each such configuration, by the name of the marker file of that
# configuration, the digest of what each profile holds
# (`lib.caisson.integrations.profilesSetBySystemConfiguration`). The identity leaves
# those configurations out, so these digests are what tells a
# configuration built from another version that the switch set its
# profile to something else.
#
# A configuration nested in this configuration, at any depth, gets the
# result of the same childless evaluation through the manifest of that
# configuration, so it computes the same identity from the same source.
# Its standalone activation, such as the one `home-manager switch` runs,
# compares the two (`lib.caisson.integrations.driftCheckOf`), and warns
# when they differ. The activation that this configuration runs when it
# is activated itself checks nothing, since it activates the nested
# configuration in the version it was built with.
#
# The module is registered under the `generic` class alone, and the
# `nixos`, `darwin`, and `systemManager` modules `default` import it.
# The file is written only when a configuration nested in this
# configuration checks the file
# (`lib.caisson.integrations.checksMarkerOf`), because computing the
# identity runs the childless evaluation. A nested configuration checks
# it when the top configuration publishes that configuration, with its
# standalone activation, as a structural or flake-parts top configuration does
# (`lib.caisson.integrations.activatedApartOf`). A configuration the
# top configuration does not publish is activated only by an activation that
# starts above it, which activates it in the version it was built with,
# so this configuration writes no file for it. It is
# not written in the childless evaluation, and not in a configuration
# without `environment.etc`, which the nixos-minimal integration can
# produce.
{ closure-lib, ... }:
{
  config,
  lib,
  options,
  ...
}:
let
  inherit (lib.caisson) evalManifest;
  selection = lib.caisson.integrations;

  hasEtc = options ? environment && options.environment ? etc;

  # The core module of the class of this configuration, which declares
  # `caisson.exports`, looked up by the type of the configuration.
  coreModule =
    {
      nix-darwin = closure-lib.caisson.modules.darwin.core;
      system-manager = closure-lib.caisson.modules.systemManager.core;
    }
    .${evalManifest.type or "nixos"} or closure-lib.caisson.modules.nixos.core;

  checking = builtins.filter (selection.checksMarkerOf evalManifest) config.caisson.exports.configurations;
  checked = checking != [ ];

  marker = selection.markerOf evalManifest;

  # The profiles this configuration sets for the configurations that check its
  # marker (`profilesSetBySystemConfiguration`), by the name of the marker file of each
  # configuration.
  profiles = builtins.listToAttrs (
    builtins.concatMap (
      entry:
      let
        digests = selection.profilesSetBySystemConfiguration entry.manifest;
      in
      if digests == { } then
        [ ]
      else
        [
          {
            name = selection.markerFileName entry.manifest;
            value = digests;
          }
        ]
    ) checking
  );

  text =
    if profiles == { } then
      marker.text
    else
      builtins.toJSON {
        inherit (marker) identity;
        inherit profiles;
      };
in
{
  imports = [ coreModule ];

  # `optionalAttrs` and not `mkIf` decides whether the option is defined
  # at all: a definition under `mkIf false` is still a definition, and
  # NixOS refuses a definition of an option that no module declares.
  config = lib.optionalAttrs hasEtc (
    lib.mkIf (!evalManifest.childless && checked && marker != null) {
      environment.etc."caisson/marker.json".text = text;
    }
  );
}
