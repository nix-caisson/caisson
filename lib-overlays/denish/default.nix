# SPDX-License-Identifier: MIT
#
# Aspects: a module per class under a name. A project registers an
# aspect in the classes nixos, darwin and systemManager, whose
# configurations hold home-manager and hjem configurations, and
# registers its home-manager and hjem parts as modules of those
# classes. The aspect, selected in a configuration of the class nixos,
# darwin or systemManager, imports the part of that class and adds the
# home-manager and hjem parts to the defaults of its child
# configurations of those classes, through
# `caisson.forChildren.extraDefaultModuleImports`.
#
# A composition takes this entry by naming it in a selection, since it
# is not among the entries caisson's `default` imports:
#
#   extraLibOverlayImports = lib: [ lib.caisson-core.libManifest.libOverlays."caisson/denish" ];
{ mkLibOverlay, ... }:

{

  imports = [
    # The library of nixpkgs, which this overlay calls through the
    # composed library, imported by key so it is composed wherever
    # this is.
    ((mkLibOverlay ../nixpkgs-lib) // { key = "nixpkgs-lib"; })
  ];

  overlay =
    final: prev:
    let

      # The classes whose configurations hold configurations of other
      # classes, and those classes.
      childClasses = {
        nixos = [
          "homeManager"
          "hjem"
        ];
        darwin = [
          "homeManager"
          "hjem"
        ];
        systemManager = [
          "homeManager"
          "hjem"
        ];
      };

    in
    {

      caisson = (prev.caisson or { }) // {

        denish = {

          # The module of an aspect whose parts are `parts`, by class.
          # A part of the class nixos, darwin or systemManager is a
          # module. A part of the class homeManager or hjem is a module
          # registered in that class, such as
          # `closure-lib.caisson.modules.homeManager.gaming`, since a
          # selection holds registered modules.
          #
          # Imported in a configuration, the module imports the part of
          # the class of that configuration, when there is one. In a
          # configuration of the class nixos, darwin or systemManager,
          # it also adds the homeManager part and the hjem part to
          # `caisson.forChildren.extraDefaultModuleImports` of their
          # classes. Every home-manager or hjem configuration nested in
          # that configuration then gets the part by default. Its selection record
          # shows the part with the name path of the configuration that
          # selected the aspect and the file that registers the aspect.
          # A home-manager or hjem configuration that passes
          # `moduleImports` does not get it.
          mkAspect =
            parts:
            { _class, ... }:
            let
              children = builtins.filter (child: parts ? ${child}) (childClasses.${_class} or [ ]);
            in
            {
              imports = if parts ? ${_class} then [ parts.${_class} ] else [ ];
            }
            // (
              if children == [ ] then
                { }
              else
                {
                  caisson.forChildren.extraDefaultModuleImports = final.genAttrs children (
                    child: _lib: [ parts.${child} ]
                  );
                }
            );

        };

      };

    };

}
