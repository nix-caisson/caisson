# SPDX-License-Identifier: MIT
#
# What a NixOS configuration gives the home-manager configurations
# nested in that NixOS configuration.
#
# A configuration gives things to its child configurations through the
# options under `caisson.forChildren`. This file adds the home-manager
# module `nixos-parent` to the modules that a home-manager
# configuration nested in this NixOS configuration imports by default.
# It adds the hjem module `nixos-parent` to the default modules of a
# hjem configuration nested in this NixOS configuration.
#
# `nixos-parent` is the module caisson registers as
# `modules/homeManager/nixos-parent`. It sets the options of a
# home-manager configuration that come from the parent NixOS
# configuration: the home directory and the user ID of the
# account, and the Nix of the NixOS configuration. home-manager has a NixOS module that sets the same options
# in the home-manager configurations it embeds, and caisson does not
# use that NixOS module.
#
# There are two ways to take this out. A NixOS configuration that
# passes `moduleImports` selects its modules itself, and then no
# home-manager configuration nested in that NixOS configuration gets
# `nixos-parent` from here.
# A home-manager configuration that passes `moduleImports` selects its
# modules itself, and then that home-manager configuration does not get
# it.
#
# `closure-lib` is the library of caisson, where `nixos-parent` is
# registered under that name.
{ closure-lib }:
{ ... }:
{
  caisson.forChildren.extraDefaultModuleImports.homeManager = _lib: [
    closure-lib.caisson.modules.homeManager.nixos-parent
  ];

  # The hjem module `nixos-parent` sets the home directory of a hjem
  # configuration nested in this NixOS configuration from the
  # account of its user, and refuses a user the NixOS configuration has
  # no account for.
  caisson.forChildren.extraDefaultModuleImports.hjem = _lib: [
    closure-lib.caisson.modules.hjem.nixos-parent
  ];
}
