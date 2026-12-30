# SPDX-License-Identifier: MIT
#
# What this configuration gives the nearest configurations of a class
# nested in this configuration: additions to the default selection of
# that class. An addition for a class passes through the nested
# configurations of other classes, such as a structural group or a disk
# layout, and is given to the first configurations of its class on each
# path down. The configurations nested in those first configurations do
# not get it. This configuration is not among those it is given to.
# The additions are read from the result of the childless evaluation of
# this configuration. The child configurations are built against that
# result.
{ lib, ... }:
{
  options.caisson.forNearestChildren = {

    extraDefaultModuleImports = lib.mkOption {
      type = lib.types.attrsOf (lib.types.functionTo (lib.types.listOf lib.types.raw));
      default = { };
      example = lib.literalExpression ''
        {
          nixos = lib: [ lib.caisson.modules.nixos."caisson/colmena-deployment" ];
        }
      '';
      description = ''
        Additions to the default selection of a class for the nearest
        configurations of that class nested in this configuration: by
        class, a function of the lib of such a configuration returning
        registered modules. A configuration of the class is a nearest
        configuration when no other configuration of the class sits between it
        and this configuration. Configurations of other classes and
        systems between the two do not count.

        A nearest configuration that passes no `moduleImports` gets
        every entry named `default`, then the additions of
        `caisson.forChildren.extraDefaultModuleImports` of the levels
        above it, then these, those of the levels above first. A
        configuration nested in a nearest configuration does not
        get them. A configuration that passes `moduleImports` selects
        its modules itself and gets none of them. Definitions from
        several modules are concatenated.

        Use this option for what the nearest configurations of a class
        live on, such as the deployment of a node or the disk layout of
        a NixOS configuration, and `caisson.forChildren.extraDefaultModuleImports`
        for what applies to the configurations of the class nested in
        this configuration at any depth.

        A module listed here is a module registered in the
        composition, on `mkLib` or by a project, in the class it is
        added for or in the class generic. A configuration that gets
        the additions of a class refuses a module registered in
        another class.

        A key is the class of the configurations of an integration of
        the library or of caisson, such as `nixos` or `homeManager`,
        or a class other than generic with a registered module. This
        configuration refuses any other key, with the closest class,
        and the refusal fails the outputs of this configuration alone.
      '';
    };

    excludedDefaultModuleImports = lib.mkOption {
      type = lib.types.attrsOf (lib.types.functionTo (lib.types.listOf lib.types.raw));
      default = { };
      example = lib.literalExpression ''
        {
          nixos = lib: [ lib.caisson.modules.nixos.desktop ];
        }
      '';
      description = ''
        Registered modules removed from the default selection of a
        class for the nearest configurations of that class nested in
        this configuration: by class, a function of such a
        configuration's lib that returns registered modules. They go
        to the configurations that get the additions of
        `extraDefaultModuleImports` in this option. Each module is
        matched by its registry key and removed from the default
        selection as
        `caisson.forChildren.excludedDefaultModuleImports` removes it.
        Naming a module that the default selection does not hold is
        not an error. Definitions from several modules are
        concatenated.
      '';
    };

    extraDefaultTags = lib.mkOption {
      type = lib.types.attrsOf (lib.types.listOf lib.types.str);
      default = { };
      example = {
        nixos = [ "deployed" ];
      };
      description = ''
        Tags added to the default tags of the nearest configurations
        of a class nested in this configuration, by class. They go to
        the configurations that get the additions of
        `extraDefaultModuleImports` in this option. A configuration
        constructed with `tags`
        replaces its default tags and does not get them. Definitions
        from several modules are concatenated.
      '';
    };

    excludedDefaultTags = lib.mkOption {
      type = lib.types.attrsOf (lib.types.listOf lib.types.str);
      default = { };
      example = {
        nixos = [ "backed-up" ];
      };
      description = ''
        Tags removed from the default tags of the nearest
        configurations of a class nested in this configuration, by
        class. They go to the configurations that get the additions
        of `extraDefaultModuleImports` in this option. Naming a
        tag that the default tags do not hold is not an error.
        Definitions from several modules are concatenated.
      '';
    };

    unsafeCrossChildReferences = lib.mkOption {
      type = lib.types.attrsOf lib.types.bool;
      default = { };
      example = {
        nixos = true;
      };
      description = ''
        By class, whether the nearest configurations of that class
        nested in this configuration get the result of the full
        evaluation of this configuration, with its children, as
        `lib.caisson-core.evalManifest.crossChildLevel`, beside the
        result of the childless evaluation, which `osConfig`,
        `nearestOf`, `parent` and the other readers of their ancestors
        give. The configurations of other classes do not get it.
        Only the configurations of the classes it names get it from
        caisson, in their full evaluation. Among them, only a
        configuration that an integration's `mkConfiguration` returns,
        or a deferred configuration, gets the full result. A child
        declared as a plain function of `{ name, parent }` receives a
        parent without the full result. So a configuration that the
        function builds does not get the full result, even when this
        setting names its class. The childless manifest of a
        configuration that gets the full result, which the
        configurations nested in it read, and the lib in its childless
        value hold null as `crossChildLevel`. An integration that
        passes the evaluated value of a configuration to other
        configurations, as colmena's `nodes` and NixOps4's `members`
        do, passes what that value holds, so a reader of that value can
        read its `crossChildLevel`. The setting passes
        through configurations of other classes, as the additions above
        do. So it applies to a NixOS configuration nested in a structural
        group or a disk layout that this configuration declares. A
        configuration that the setting applies to can refer to the
        settings of any
        configuration nested in this configuration, and a loop between
        them is a Nix
        infinite recursion, which the childless evaluation otherwise
        rules out.

        A setting through `caisson.forDirectChildren` beats a setting
        here, which beats a setting through `caisson.forChildren`, and within one
        container the nearest parent that sets it wins. This setting
        connects at the nearest configurations of its class whether or
        not it wins there.

        A key is the class of the configurations of an integration of
        the library or of caisson, such as `nixos` or `homeManager`,
        or a class other than generic with a registered module. This
        configuration refuses any other key, with the closest class,
        and the refusal fails the outputs of this configuration alone.
      '';
    };

  };
}
