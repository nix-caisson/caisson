# SPDX-License-Identifier: MIT
#
# What this configuration gives its direct child configurations of a
# class: additions to the default selection of that
# class, and whether they get the result of the full evaluation of
# this configuration. A direct child is the first configuration below
# this one on each path that is not structural. Systems and structural
# configurations do not count as levels, so a configuration evaluated
# per system, or declared in a structural configuration declared
# here, is a direct child. Nothing here passes through a configuration
# of another integration, and the configurations nested in a direct
# child do not get it. It is taken from this configuration's childless
# evaluation. The child configurations are built against that result.
{ lib, ... }:
{
  options.caisson.forDirectChildren = {

    extraDefaultModuleImports = lib.mkOption {
      type = lib.types.attrsOf (lib.types.functionTo (lib.types.listOf lib.types.raw));
      default = { };
      example = lib.literalExpression ''
        {
          nixos = lib: [ lib.caisson.modules.nixos.site-base ];
        }
      '';
      description = ''
        With this option, a configuration adds modules to the default
        selection of its direct child configurations.

        The additions are keyed by class, as the additions of
        [`caisson.forChildren.extraDefaultModuleImports`](#caissonforchildrenextradefaultmoduleimports)
        are. A direct child is the first configuration below this one on
        each path that is not structural. A system adds no level of
        nesting, and neither does a structural configuration. So a
        configuration evaluated per system and declared here is a direct
        child, and so is a configuration declared in a structural
        configuration that this configuration declares. A structural
        configuration does not get the additions. The additions do not
        pass through a configuration of any other integration, and the
        children of a direct child do not get them.

        A structural configuration that sets this option adds to what it
        passes on. Its direct children get the additions from the
        configurations above it first, then the additions it sets.

        A direct child that passes no `moduleImports` gets every entry
        named `default`, then the
        `caisson.forChildren.extraDefaultModuleImports` additions from
        the configurations above it, then the
        `caisson.forNearestChildren.extraDefaultModuleImports`
        additions, then these. Where an addition here and a
        `forNearestChildren` addition are the same module, matched by
        its key, the module system applies the module once.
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
        default selection of its direct child configurations.

        The exclusions apply to the same direct children as the
        additions of
        [`caisson.forDirectChildren.extraDefaultModuleImports`](#caissonfordirectchildrenextradefaultmoduleimports),
        through structural configurations, and they are matched and
        applied as those of
        [`caisson.forChildren.excludedDefaultModuleImports`](#caissonforchildrenexcludeddefaultmoduleimports)
        are.
      '';
    };

    extraDefaultTags = lib.mkOption {
      type = lib.types.attrsOf (lib.types.listOf lib.types.str);
      default = { };
      example = {
        nixos = [ "rack-a" ];
      };
      description = ''
        With this option, a configuration adds tags to the default tags
        of its direct child configurations.

        The tags apply to the same direct children as the additions of
        [`caisson.forDirectChildren.extraDefaultModuleImports`](#caissonfordirectchildrenextradefaultmoduleimports),
        through structural configurations. They are applied as those of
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
        tags of its direct child configurations.

        The exclusions apply to the same direct children as the
        additions of
        [`caisson.forDirectChildren.extraDefaultModuleImports`](#caissonfordirectchildrenextradefaultmoduleimports),
        through structural configurations. They are applied as those of
        [`caisson.forChildren.excludedDefaultTags`](#caissonforchildrenexcludeddefaulttags)
        are.
      '';
    };

    unsafeCrossChildReferences = lib.mkOption {
      type = lib.types.attrsOf lib.types.bool;
      default = { };
      example = {
        caisson-nixops4-resource = true;
      };
      description = ''
        This option lets the direct child configurations of this
        configuration use the settings of the other configurations
        nested in it. A loop between their settings is then a Nix
        infinite recursion.

        The option says, by class, whether the direct child
        configurations of that class get the result of this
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
        that value can use its `crossChildLevel`. A configuration it applies
        to can refer to settings in any configuration nested in this
        configuration. A loop between them is a Nix infinite recursion.
        The setting applies to the same direct children as the additions
        of `caisson.forDirectChildren.extraDefaultModuleImports`,
        through structural configurations. A setting that a structural
        configuration makes through this option replaces the one passed
        down to it. This setting takes precedence over one through
        `caisson.forNearestChildren` or `caisson.forChildren`.
      '';
    };

  };
}
