# SPDX-License-Identifier: MIT
#
# A home-manager module that imports the `generic` registry entry
# `drift-warning`, which declares `caisson.drift.warn`, with which a
# home-manager configuration turns off its drift check. The home-manager
# configuration is nested in a configuration that has an activation,
# such as a NixOS, nix-darwin, or system-manager configuration.
#
# The configuration above activates the home-manager configuration each
# time it is activated itself, and then the two are of the same version.
# The user can also activate the home-manager configuration on its own,
# with `home-manager switch`, built from the source the user has checked
# out. That source can describe a different version of the
# configurations above than the version that is applied. Each of them
# records what it applied in a marker (the module `activation-marker`
# of its class).
#
# The home-manager integration publishes, as the `activationPackage`
# that `home-manager switch` builds, the standalone activation of the
# home-manager configuration (`standaloneActivationPackage` of its
# outputs). Its `activate` compares each marker with the identity of
# that configuration as the home-manager configuration was built for
# it, prints a warning when they differ or when the marker is missing,
# and then runs the activation of the home-manager configuration. The
# check does not stop the activation. The activation that the
# configuration above runs is `activationPackage` of the outputs, which
# checks nothing.
#
# When the NixOS configuration installs the packages of the
# home-manager configuration (`caisson.useUserPackages`), the marker of
# the NixOS configuration also records the digest of the `home.path` it
# installed, and the check warns when it differs from the `home.path` of
# this home-manager configuration. A `home-manager switch` built from a
# newer source than the applied NixOS configuration then warns that the
# packages are those the NixOS configuration applied.
#
# The check is `lib.caisson.integrations.driftCheckOf`. A home-manager
# configuration with no configuration with an activation above it, or
# one the top configuration does not publish, such as a home-manager
# configuration nested in a NixOS configuration that is the top configuration,
# has nothing to check, and its standalone activation is its activation
# (`lib.caisson.integrations.activatedApartOf`).
#
# caisson's `default` home-manager module imports this module.
{ closure-lib, ... }:
{ ... }:
{
  imports = [ closure-lib.caisson.modules.generic.drift-warning ];
}
