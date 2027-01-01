# SPDX-License-Identifier: MIT
#
# What this configuration gives the nearest configurations of a class
# nested in this configuration: additions to the default selection of
# that class. An addition for a class passes through the nested
# configurations of other classes, such as a structural group or a disk
# layout, and is given to the first configurations of its class on each
# path down. The configurations nested in those first configurations do
# not get it. This configuration is not among those it is given to.
# The additions are taken from the result of the childless evaluation of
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
        With this option, a configuration adds modules to the default
        selection of the nearest configurations of a class nested in it.
        The configurations nested in those get nothing from it.

        The additions are keyed by class, as the additions of
        [`caisson.forChildren.extraDefaultModuleImports`](#caissonforchildrenextradefaultmoduleimports)
        are. Each addition is a function of the lib that such a
        configuration runs on, and it returns registered modules. A
        configuration of the class is a nearest configuration when no
        other configuration of the class sits between it and this
        configuration. Configurations of other classes and systems
        between them do not count, so a NixOS configuration nested in a
        structural group or in a disk layout that this configuration
        declares gets the additions.

        A nearest configuration that passes no `moduleImports` gets
        every entry named `default`, then the
        `caisson.forChildren.extraDefaultModuleImports` additions from
        the configurations above it, then these, those of the
        configurations further up first. A child of a nearest
        configuration does not get them. A configuration that passes
        `moduleImports` selects its modules itself and gets none of
        them.

        We recommend this option for modules that come from the
        configuration that holds the nearest configurations of a class,
        such as a node deployment or a NixOS disk layout, and
        `caisson.forChildren.extraDefaultModuleImports` for modules
        that apply to the configurations of a class on every level of
        nesting.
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
        With this option, a configuration removes modules from the
        default selection of the nearest configurations of a class
        nested in it. The configurations nested in those keep them.

        The exclusions apply to the same configurations as the additions
        of
        [`caisson.forNearestChildren.extraDefaultModuleImports`](#caissonfornearestchildrenextradefaultmoduleimports),
        and they are matched and applied as those of
        [`caisson.forChildren.excludedDefaultModuleImports`](#caissonforchildrenexcludeddefaultmoduleimports)
        are.
      '';
    };

    extraDefaultTags = lib.mkOption {
      type = lib.types.attrsOf (lib.types.listOf lib.types.str);
      default = { };
      example = {
        nixos = [ "deployed" ];
      };
      description = ''
        With this option, a configuration adds tags to the default tags
        of the nearest configurations of a class nested in it.

        The tags apply to the same configurations as the additions of
        [`caisson.forNearestChildren.extraDefaultModuleImports`](#caissonfornearestchildrenextradefaultmoduleimports).
        They are applied as those of
        [`caisson.forChildren.extraDefaultTags`](#caissonforchildrenextradefaulttags)
        are.
      '';
    };

    excludedDefaultTags = lib.mkOption {
      type = lib.types.attrsOf (lib.types.listOf lib.types.str);
      default = { };
      example = {
        nixos = [ "backed-up" ];
      };
      description = ''
        With this option, a configuration removes tags from the default
        tags of the nearest configurations of a class nested in it.

        The exclusions apply to the same configurations as the additions
        of
        [`caisson.forNearestChildren.extraDefaultModuleImports`](#caissonfornearestchildrenextradefaultmoduleimports).
        They are applied as those of
        [`caisson.forChildren.excludedDefaultTags`](#caissonforchildrenexcludeddefaulttags)
        are.
      '';
    };

    unsafeCrossChildReferences = lib.mkOption {
      type = lib.types.attrsOf lib.types.bool;
      default = { };
      example = {
        nixos = true;
      };
      description = ''
        This option lets the nearest configurations of a class nested in
        this configuration use the settings of the other configurations
        nested in it. A loop between their settings is then a Nix
        infinite recursion.

        The option says, by class, whether the nearest configurations of
        that class nested in this configuration get the result of this
        configuration's full evaluation, with its children, as
        `lib.caisson.evalManifest.crossChildLevel`. They get it in
        addition to the result of the childless evaluation. `osConfig`,
        `nearestOf`, `parent`, and the other readers of their ancestors
        give the childless result. The configurations of other classes
        do not get the full result. Only the configurations of the
        classes it names get it from caisson, in their full evaluation.
        Of those, only a configuration that an integration's
        `mkConfiguration` returns, or a deferred configuration, gets it.
        A child declared as a plain function of `{ name, parent }`
        receives a parent without the full result. So a configuration
        that the function builds does not get the full result, even
        when this option names its class. Their childless manifest,
        which the configurations nested in them use, and the lib in
        their childless value hold null as `crossChildLevel`. An
        integration that passes the evaluated value of a configuration
        to other configurations, as colmena's `nodes` and NixOps4's
        `members` do, passes what that value holds, so code that gets
        that value can use its `crossChildLevel`. The setting passes through
        configurations of other classes, as the additions of
        `caisson.forNearestChildren.extraDefaultModuleImports` do. A
        configuration it applies to can refer to settings in any
        configuration nested in this configuration. A loop between them
        is a Nix infinite recursion.

        The upstream-compatible colmena integration builds colmena's
        `nodes` argument in the colmena configuration's full evaluation,
        from the NixOS configurations that the colmena configuration
        declares. It hands `nodes` to each node, so colmena nodes need no
        setting here. A setting through `caisson.forDirectChildren`
        takes precedence over a setting through this option, which
        takes precedence over a setting through `caisson.forChildren`.
        Within a container, the nearest parent that sets it wins. This setting goes no deeper than the
        nearest configurations of its class, and the configurations
        nested in those do not receive it. That holds even where a
        setting through `caisson.forDirectChildren` takes precedence
        over it in those
        nearest configurations.
      '';
    };

  };
}
