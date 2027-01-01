# SPDX-License-Identifier: MIT
#
# The `default` darwin module caisson registers. A nix-darwin configuration
# imports every registered module named `default` unless it passes
# `moduleImports`, so this is what a nix-darwin configuration gets from
# caisson when it does not select its modules itself.
#
# It holds what a nix-darwin configuration does for the home-manager,
# hjem, nvf, nixvim, and nemacs configurations nested in that
# nix-darwin configuration:
#
# - `./caisson/forDirectChildren.nix` gives each home-manager
#   configuration declared in the nix-darwin configuration the
#   home-manager module `darwin-parent`, and each hjem configuration
#   declared in it the hjem module `darwin-parent`. Both set the
#   options that come from the nix-darwin configuration.
# - The registered module `home-manager-activation` activates the
#   home-manager configurations when the nix-darwin configuration is
#   activated.
# - The registered module `hjem-activation` writes the launchd agents
#   that apply the hjem configurations.
# - The registered module `profile-activation` activates the profile of
#   each nvf, nixvim, or nemacs configuration nested in the nix-darwin
#   configuration, and puts the `bin` directory of each on `PATH`.
#
# The registered `generic` module `activation-marker` writes a file
# under `/etc` that names what the nix-darwin configuration applied.
# Every configuration with an activation that is nested in the
# nix-darwin configuration, such as a home-manager configuration,
# compares against that file when it is activated by hand. It warns
# when it was built for a different version of the nix-darwin
# configuration.
#
# The parts read options of caisson's core module. The core module
# leaves its options out when the library of the configuration is not a
# caisson composition, so the parts are left out in the same case.
{ closure-lib, mkModule, ... }:
{ lib, ... }:
{
  imports =
    if lib ? caisson && lib ? caisson-core then
      [
        (mkModule ./caisson)
        closure-lib.caisson.modules.darwin.home-manager-activation
        closure-lib.caisson.modules.darwin.hjem-activation
        closure-lib.caisson.modules.darwin.profile-activation
        closure-lib.caisson.modules.generic.activation-marker
      ]
    else
      [ ];
}
