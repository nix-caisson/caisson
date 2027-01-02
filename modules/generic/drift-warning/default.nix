# SPDX-License-Identifier: MIT
#
# The module that the `default` modules of the `hjem`, `nvf`, `nixvim`
# and `nemacs` classes import, and that the home-manager module
# `activation-drift` imports. A configuration of any of these classes
# imports every registered module named `default` unless it passes
# `moduleImports`.
#
# It declares `caisson.drift.warn`. The `activate` of the standalone
# activation of the configuration checks for drift against the
# configurations above it: for a home-manager configuration, before it
# runs the activation of the home-manager configuration, for a hjem
# configuration, before it runs `hjem standalone switch`, and for an
# nvf, nixvim, or nemacs configuration, which is kept in a separate Nix
# profile, before it points the profile at the program
# (`lib.caisson.integrations.profileOf`). The option turns the warning
# off.
{ ... }:
{ lib, ... }:
{
  options.caisson.drift.warn = lib.mkOption {
    type = lib.types.bool;
    default = true;
    example = false;
    description = ''
      This option says whether a configuration's standalone activation
      warns when the configuration was built for a different version of
      the configuration above it.

      A home-manager configuration that imports
      `caisson/activation-drift` declares it, and the home-manager
      `default` module imports that module. A hjem, nvf, nixvim, or
      nemacs configuration declares it when it imports the `default`
      module of its class.

      The standalone activation is the activation a top configuration
      publishes, which `home-manager switch` runs for a home-manager
      configuration. Its check for that difference is the drift check.
      The activation that a configuration above runs when that
      configuration is activated checks nothing either way.

      A configuration above records what it applied in a marker file,
      `/etc/caisson/marker.json` for a NixOS configuration. The
      standalone activation compares the marker with that configuration
      as it is in the source this configuration was built from. It
      checks each configuration with an activation above it, up to the
      first NixOS, nix-darwin, or system-manager configuration.

      The comparison leaves out the child configurations of the
      configuration above, such as the home-manager configurations
      nested in a NixOS configuration. A change to a home-manager
      configuration does not cause a warning, with one exception. A
      home-manager configuration that sets
      [`caisson.useUserPackages`](#caissonuseuserpackages) has its
      packages installed by the NixOS configuration, and the marker
      that the NixOS configuration writes also records the digest of
      the `home.path` it installed. The standalone activation of that
      home-manager configuration warns when its `home.path` differs
      from that digest. The warning does not stop the activation.

      With `false`, the standalone activation runs with no check.

      See [drift detection](./lib.md#drift-detection-caissonactivation-marker-moduleshomemanagercaissonactivation-drift)
      for what the marker holds and what is compared.
    '';
  };
}
