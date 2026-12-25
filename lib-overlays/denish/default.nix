# SPDX-License-Identifier: MIT
#
# Aspects: a module per class under a name. Every part of an aspect is
# a module registered in its class, such as
# `closure-lib.caisson.modules.nixos.gaming` for the NixOS part. The
# aspect ties those modules together. A project registers the aspect
# in the class generic, so a configuration of any class can select
# it. Selected in a configuration, the aspect imports the part whose
# class is the class of that configuration. Selected in a configuration
# of the class nixos, darwin, or systemManager, it also adds the
# home-manager and hjem parts to the defaults of the child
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

      # The registry key of a module read from `lib.caisson.modules`,
      # `modules.<class>.<name>`, without the project that registered
      # it. Null for any other value.
      registryKeyOf =
        part:
        let
          key = if builtins.isAttrs part then part.key or null else null;
          parts = if builtins.isString key then builtins.match "(modules\\.[^.]+\\..*)@.*" key else null;
        in
        if parts == null then null else builtins.head parts;

      # `parts`, each checked to be a module registered in its class.
      # A part with no registry key, or with the key of another class,
      # is refused with its class.
      checkedParts =
        parts:
        builtins.mapAttrs (
          class: part:
          let
            key = registryKeyOf part;
            registration = ''
              Register the part as a module of the class `${class}`, in the `modules` field
              of the mkLib call or in a project the mkLib call lists, and name it as
              `closure-lib.caisson.modules.${class}.<name>`.
            '';
          in
          if key == null then
            throw ''
              lib.caisson.denish.mkAspect: the part of the class `${class}` is not a
              registered module. Every part of an aspect is a module registered in its
              class.
              ${registration}''
          else if !final.hasPrefix "modules.${class}." key then
            throw ''
              lib.caisson.denish.mkAspect: the part of the class `${class}` is the
              registered module `${key}`, of another class. Every part of an aspect is a
              module registered in its class.
              ${registration}''
          else
            part
        ) parts;

    in
    {

      caisson = (prev.caisson or { }) // {

        denish = {

          # The module of an aspect whose parts are `parts`, by class.
          # Every part is a module registered in its class, named
          # through `closure-lib.caisson.modules.<class>.<name>`, such
          # as `closure-lib.caisson.modules.homeManager.gaming` for the
          # homeManager part. A part that is not a registered module of
          # its class is refused. A project registers the aspect in the
          # class generic, so a configuration of any class selects it.
          #
          # Imported in a configuration, the module imports the part of
          # the class of that configuration, when there is one. In a
          # configuration of the class nixos, darwin or systemManager,
          # it also adds the homeManager part and the hjem part to
          # `caisson.forChildren.extraDefaultModuleImports` of their
          # classes. Every home-manager or hjem configuration nested in
          # that configuration then gets the part by default. Its
          # selection record shows the part with the name path of the
          # configuration that selected the aspect and the file that
          # registers the aspect. A home-manager or hjem configuration
          # that passes `moduleImports` does not get it.
          mkAspect =
            parts:
            let
              checked = checkedParts parts;
              # Every part checked when the aspect is read, whatever
              # the class of the configuration it lands in.
              allChecked = builtins.foldl' (forced: part: builtins.seq part forced) null (
                builtins.attrValues checked
              );
            in
            builtins.seq allChecked (
              { _class, ... }:
              let
                children = builtins.filter (child: checked ? ${child}) (childClasses.${_class} or [ ]);
              in
              {
                imports = if checked ? ${_class} then [ checked.${_class} ] else [ ];
              }
              // (
                if children == [ ] then
                  { }
                else
                  {
                    caisson.forChildren.extraDefaultModuleImports = final.genAttrs children (
                      child: _lib: [ checked.${child} ]
                    );
                  }
              )
            );

        };

      };

    };

}
