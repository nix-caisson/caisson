# SPDX-License-Identifier: MIT
#
# The options of caisson: the part of the framework module that is the
# same for every class other than `nixpkgsConfig`, the class of a
# package config. It declares the composition's manifest, the
# registry selectors (`caisson.libOverlays`, `caisson.pkgOverlays`,
# `caisson.modules.<class>`, `caisson.evalDataDirs`,
# `caisson.sourceDirs`),
# `caisson.exports`, what the selectors chose, which a top configuration returns and
# any other configuration exports to its parent, and, through
# `childrenModuleOfLib` of the composed library, the child
# configurations a configuration declares
# (`caisson.children.<integration>`). The integrations are those
# of `lib`, so an integration that a project
# adds to `lib.caisson` from its library overlay gets the option in
# every configuration whose library composes that overlay, the same as
# the integrations of caisson. Registered under the
# class-free `generic` class
# (flake-parts' name for a module any class may import). The `core`
# module of every class that has one imports this entry; those of
# `structural` and `flake` also add `perSystem`. What the modules declared here need
# comes through `lib`, the composed library in specialArgs.
#
# In a module evaluation whose library is not a caisson composition the
# module declares nothing: a module list that carries it can be handed
# to an evaluator that runs on a library of its making, as
# home-manager's NixOS module does for the home-manager configurations
# it embeds.
{ closure-lib, ... }:
{ lib, ... }:
{
  imports =
    if lib ? caisson && lib ? caisson-core then
      [
        ./manifest.nix
        ./checkCategories.nix
        ./checkStages.nix
        (import ./classKeys.nix { inherit closure-lib; })
        ./children.nix
        ./evalDataDirs.nix
        ./exportedChecks.nix
        ./exports.nix
        ./forChildren.nix
        ./forDirectChildren.nix
        ./forNearestChildren.nix
        ./libOverlays.nix
        ./modules.nix
        ./pkgOverlays.nix
        ./sourceDirs.nix
      ]
      ++ (if lib.caisson ? integrations then [ lib.caisson.integrations.childrenModuleOfLib ] else [ ])
    else
      [ ];
}
