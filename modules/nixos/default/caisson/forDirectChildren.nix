# SPDX-License-Identifier: MIT
#
# What a NixOS configuration gives the home-manager configurations and
# the hjem configurations declared in it.
#
# A configuration gives things to its direct child configurations
# through the options under `caisson.forDirectChildren`. This file adds
# the home-manager module `nixos-parent` to the modules that a
# home-manager configuration declared in this NixOS configuration
# imports by default. It adds the hjem module `nixos-parent` to the
# default modules of a hjem configuration declared in this NixOS
# configuration.
#
# `nixos-parent` is the module caisson registers as
# `modules/homeManager/nixos-parent`. It sets the options of a
# home-manager configuration that come from the parent NixOS
# configuration: the home directory and the user ID of the account, and
# the Nix of the NixOS configuration. home-manager has a NixOS module
# that sets the same options in the home-manager configurations it
# embeds, and caisson does not use that NixOS module.
#
# A home-manager or hjem configuration gets these modules when it is
# declared in this NixOS configuration, directly or through structural
# configurations. One declared in a NixOS, nix-darwin, or
# system-manager configuration nested here gets the parent modules of
# that configuration.
#
# There are two ways to take this out. A NixOS configuration that
# passes `moduleImports` selects its modules itself, and then no
# home-manager configuration declared in that NixOS configuration gets
# `nixos-parent` from here. A home-manager configuration that passes
# `moduleImports` selects its modules itself, and then that
# home-manager configuration does not get it.
#
# `closure-lib` is the library of caisson, where `nixos-parent` is
# registered under that name.
{ closure-lib }:
{ ... }:
{
  caisson.forDirectChildren.extraDefaultModuleImports.homeManager = _lib: [
    closure-lib.caisson.modules.homeManager.nixos-parent
  ];

  # The hjem module `nixos-parent` sets the home directory of a hjem
  # configuration declared in this NixOS configuration from the account
  # of its user, and refuses a user the NixOS configuration has no
  # account for.
  caisson.forDirectChildren.extraDefaultModuleImports.hjem = _lib: [
    closure-lib.caisson.modules.hjem.nixos-parent
  ];
}
