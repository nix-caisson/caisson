# SPDX-License-Identifier: MIT
#
# What a nix-darwin configuration gives the home-manager configurations
# and the hjem configurations declared in it.
#
# A configuration gives things to its direct child configurations
# through the options under `caisson.forDirectChildren`. This file adds
# the home-manager module `darwin-parent` to the modules that a
# home-manager configuration declared in this nix-darwin configuration
# imports by default. It adds the hjem module `darwin-parent` to the
# default modules of a hjem configuration declared in this nix-darwin
# configuration. Each sets the options that come from the nix-darwin
# configuration: the home directory from the account of the user, and
# for a home-manager configuration the user ID and the Nix of the
# nix-darwin configuration.
#
# A home-manager or hjem configuration gets these modules when it is
# declared in this nix-darwin configuration, directly or through
# structural configurations. One declared in a NixOS or system-manager
# configuration nested here gets the parent modules of that NixOS or
# system-manager configuration.
#
# A nix-darwin configuration that passes `moduleImports` selects its
# modules itself, and then no configuration declared in that nix-darwin
# configuration gets these modules from this file. A home-manager
# configuration or hjem configuration that passes `moduleImports`
# selects its modules itself, and gets the module only if it lists it.
#
# `closure-lib` is the library of caisson, where the modules are
# registered.
{ closure-lib }:
{ ... }:
{
  caisson.forDirectChildren.extraDefaultModuleImports.homeManager = _lib: [
    closure-lib.caisson.modules.homeManager.darwin-parent
  ];

  caisson.forDirectChildren.extraDefaultModuleImports.hjem = _lib: [
    closure-lib.caisson.modules.hjem.darwin-parent
  ];
}
