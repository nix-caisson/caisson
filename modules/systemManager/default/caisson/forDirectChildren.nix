# SPDX-License-Identifier: MIT
#
# What a system-manager configuration gives the home-manager
# configurations and the hjem configurations declared in it.
#
# A configuration gives things to its direct child configurations
# through the options under `caisson.forDirectChildren`. This file adds
# the home-manager module `nixos-parent` to the modules that a
# home-manager configuration declared in this system-manager
# configuration imports by default. It adds the hjem module
# `nixos-parent` to the default modules of a hjem configuration declared
# in this system-manager configuration. The `nixos-parent` modules get
# the settings of the nearest NixOS or system-manager configuration
# above the configuration that imports them. Each sets the options that
# come from the system-manager configuration: the home directory from
# the account of the user that the system-manager configuration
# declares in `users.users`, and for a home-manager configuration the
# user ID and the Nix of the system-manager configuration.
#
# A home-manager or hjem configuration gets these modules when it is
# declared in this system-manager configuration, directly or through
# structural configurations. One declared in a NixOS, nix-darwin, or
# system-manager configuration nested here gets the parent modules of
# that configuration.
#
# A system-manager configuration that passes `moduleImports` selects
# its modules itself, and then no configuration declared in that
# system-manager configuration gets these modules from this file. A
# home-manager configuration or hjem configuration that passes
# `moduleImports` selects its modules itself, and gets the module only
# if it lists it.
#
# `closure-lib` is the library of caisson, where the modules are
# registered.
{ closure-lib }:
{ ... }:
{
  caisson.forDirectChildren.extraDefaultModuleImports.homeManager = _lib: [
    closure-lib.caisson.modules.homeManager.nixos-parent
  ];

  caisson.forDirectChildren.extraDefaultModuleImports.hjem = _lib: [
    closure-lib.caisson.modules.hjem.nixos-parent
  ];
}
