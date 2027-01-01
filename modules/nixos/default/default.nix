# SPDX-License-Identifier: MIT
#
# The `default` NixOS module caisson registers. A NixOS configuration
# imports every registered module named `default` unless it passes
# `moduleImports`, so this is what a NixOS configuration gets from
# caisson when it does not select its modules itself.
#
# `./networking` defaults the host name of the NixOS configuration to
# its attribute name in the parent's `caisson.children.nixos`
# (`laptop` for `caisson.children.nixos.laptop`), with `mkDefault`
# priority.
#
# The registered module `hjem-activation` activates the hjem
# configurations nested in the NixOS configuration, and
# `./caisson/forDirectChildren.nix` gives each one declared in it the
# hjem module `nixos-parent`, which sets the user's home directory from the account
# the NixOS configuration declares.
#
# It also holds what a NixOS configuration does for the home-manager
# configurations nested in the NixOS configuration, in these parts:
#
# - `./caisson/forDirectChildren.nix` gives each of those home-manager
#   configurations declared in it the home-manager module
#   `nixos-parent`, which sets
#   the options of the home-manager configuration that come from the
#   NixOS configuration.
# - The registered module `home-manager-activation` writes the
#   systemd units that activate those home-manager configurations.
#
# The registered module `profile-activation` activates the profile of
# each nvf, nixvim, or nemacs configuration nested in the NixOS
# configuration, and puts the `bin` directory of each on `PATH`.
#
# The registered module `activation-marker` writes a file under `/etc`
# that names what the NixOS configuration applied. Every configuration
# with an activation nested in the NixOS configuration, a
# home-manager configuration among them, compares against that file
# when it is activated by hand, and warns when it was built for a
# different version of the NixOS configuration.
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
        (mkModule ./networking)
        (mkModule ./caisson)
        closure-lib.caisson.modules.generic.home-manager-activation
        closure-lib.caisson.modules.generic.hjem-activation
        closure-lib.caisson.modules.generic.profile-activation
        closure-lib.caisson.modules.generic.activation-marker
      ]
    else
      [ ];
}
