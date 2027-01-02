# SPDX-License-Identifier: MIT
#
# What this configuration gives its child configurations and the
# configurations nested deeper in it: additions to the default selection of
# a class, which a configuration gets when it passes no `moduleImports`;
# a default package set, which a configuration runs on when neither it
# nor a configuration between selects another; and the systems that
# configurations evaluated per system are evaluated for. This
# configuration is not among those they are given to. They are taken
# from the result of the childless evaluation of this configuration. The
# child configurations are built against that result.
{ lib, ... }:
{
  options.caisson.forChildren = {

    extraDefaultModuleImports = lib.mkOption {
      type = lib.types.attrsOf (lib.types.functionTo (lib.types.listOf lib.types.raw));
      default = { };
      example = lib.literalExpression ''
        {
          nixos = lib: [ lib.caisson.modules.nixos.gaming ];
        }
      '';
      description = ''
        With this option, a configuration adds modules to the default
        selection of every configuration nested in it, however deep.
        See [Modules for nested configurations](../guides/modules.md#modules-for-nested-configurations).

        The additions are keyed by class. Each addition is a function
        that takes the lib that the nested configuration runs on and
        returns registered modules. A module listed here is registered
        in the composition, on `mkLib` or by a project. caisson refuses
        a module with no registry key, such as a module written inline.
        It does so when a nested configuration that gets the addition is
        evaluated, whether it keeps its default or passes
        `moduleImports`, and the message names the class, this
        configuration, the option, and the files that define it.
        caisson also refuses a module registered in another class than
        the one the addition is for, such as a NixOS module added for
        the `homeManager` class. The message names the module by its
        registry key, its class, and the class the addition is for. A
        module of the `generic` class states no class, and every class
        takes it.

        For each integration in the library or in caisson, the option
        takes its configuration class as a key. It also takes a class
        other than `generic` with a registered module. This
        configuration refuses any other key, such as `homeManagr`. The
        message names the option, the key, the files that set it, the
        closest class, and the classes there are. An inline module is a
        `configModule` written inline. For a key set there, the message
        names that module as the inline module, with its path, as module
        system errors do. No configuration is of the `generic` class, so
        the `generic` key is refused with that reason and with no
        closest class. A module of the `generic` class is added under
        the class of the configurations it is for. The refusal fails
        only the outputs built from this configuration. The same holds
        for `caisson.forNearestChildren.extraDefaultModuleImports` and
        `caisson.forDirectChildren.extraDefaultModuleImports`, and for
        the keys in the tag options and the `unsafeCrossChildReferences`
        options. When those options refuse the `generic` key, the
        message says to name the class of configurations that the tags or
        the setting are for.

        A configuration that passes no `moduleImports` gets every entry
        named `default` followed by these, those of the configurations
        further up first. A configuration that passes `moduleImports`
        gets what it selects in place of that default, and a
        configuration that passes `extraModuleImports` gets what that
        selects in addition. Definitions from different modules are
        concatenated.

        The name says that the option adds to the default selection, as
        `extraModuleImports` adds to a selection.
        `caisson.forChildren.defaultPkgs` and
        `caisson.forChildren.systems` replace the value a child
        configuration would otherwise get.

        caisson evaluates a configuration that declares child
        configurations twice: once without its children (the childless
        evaluation) and once with them (the full evaluation). The
        children get this option from the result of the childless
        evaluation.
      '';
    };

    excludedDefaultModuleImports = lib.mkOption {
      type = lib.types.attrsOf (lib.types.functionTo (lib.types.listOf lib.types.raw));
      default = { };
      example = lib.literalExpression ''
        {
          nixos = lib: [ lib.caisson.modules.nixos.gaming ];
        }
      '';
      description = ''
        With this option, a configuration removes modules from the
        default selection of every configuration nested in it, however
        deep.

        The exclusions are keyed by class, as the additions of
        [`caisson.forChildren.extraDefaultModuleImports`](#caissonforchildrenextradefaultmoduleimports)
        are, and the same keys are accepted. A module of the `generic`
        class is excluded under the class of the configurations it is
        excluded from. Each exclusion is a function of the lib that the
        nested configuration runs on, and it returns registered modules.
        caisson matches each module by its registry key and removes it
        from the default selection: the entries named `default` and the
        additions of `caisson.forChildren`,
        `caisson.forNearestChildren`, and `caisson.forDirectChildren`.
        The module never enters the evaluation. Excluding a module that
        the default selection does not hold is not an error. caisson
        refuses a module with no registry key, as it refuses such an
        addition.

        A configuration that passes `moduleImports` selects its modules
        itself, and no exclusion applies to it. Such a configuration
        refuses a module with no registry key in an exclusion, as every
        configuration does. A module that a configuration selects with
        `extraModuleImports` is imported even when an exclusion names
        it. The `moduleImports` account lists under `excluded` the
        entries that an exclusion removed from the default selection.
      '';
    };

    extraDefaultTags = lib.mkOption {
      type = lib.types.attrsOf (lib.types.listOf lib.types.str);
      default = { };
      example = {
        nixos = [ "office" ];
      };
      description = ''
        With this option, a configuration adds tags to the default tags
        of every configuration of a class nested in it, however deep.
        See [Tags](../guides/modules.md#tags).

        The keys are classes, as the keys of
        [`caisson.forChildren.extraDefaultModuleImports`](#caissonforchildrenextradefaultmoduleimports)
        are. A configuration gets the default tags, less the excluded
        ones, then the tags of its `extraTags` argument. A configuration
        constructed with `tags` replaces its default tags and does not
        get these. Each configuration records its tags in its
        `declaration`, which its parent records under
        `childDeclarations`.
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
        tags of every configuration of a class nested in it, however
        deep.

        The tags are removed from those that the `extraDefaultTags`
        options of the configurations above add. A tag that the
        `extraTags` argument of a configuration adds is kept. Naming a
        tag that the default tags do not hold is not an error. The keys
        are classes, as the keys of
        [`caisson.forChildren.extraDefaultModuleImports`](#caissonforchildrenextradefaultmoduleimports)
        are.
      '';
    };

    defaultPkgs = lib.mkOption {
      type = lib.types.nullOr (lib.types.functionTo lib.types.raw);
      default = null;
      example = lib.literalExpression "pkgSets: pkgSets.stable";
      description = ''
        With this option, a configuration chooses the package set that
        the configurations nested in it run on by default. See
        [Package configs](../guides/package-configs.md).

        The value is a function. It receives the package sets available
        to the nested configuration, as an attribute set by package
        config name, and returns the set to run on. With
        `pkgSets: pkgSets.stable`, the configurations nested in this
        configuration run on the package set from the package config
        named `stable` by default. A nested configuration runs on
        `stable` unless that configuration, or a configuration between
        them, is constructed with `defaultPkgs` or sets this option.
        This configuration runs on the set it was constructed with. When
        the option is null, the nested configurations get the package
        set selection that applies to this configuration.
      '';
    };

    systems = lib.mkOption {
      type = lib.types.nullOr (lib.types.listOf lib.types.str);
      default = null;
      example = [ "aarch64-linux" ];
      description = ''
        With this option, a configuration sets the systems that the
        configurations nested in it are evaluated for.

        It applies to configurations that are evaluated per system,
        such as a NixOS configuration or a home-manager configuration.
        Each of them has an evaluation result for each system listed.

        Set to `[ "aarch64-linux" ]` on a NixOS configuration for
        `x86_64-linux`, it evaluates the child configurations for
        `aarch64-linux`. A NixOS configuration that builds an image for
        an `aarch64-linux` device is an example. Set on a structural or
        flake-parts configuration, it limits the systems that the
        configurations nested in that configuration are evaluated for. A
        configuration evaluated per system, such as a NixOS or
        home-manager configuration, may list any systems. A
        configuration evaluated once, such as a structural or
        flake-parts configuration, may list only systems among those in
        force where it is declared. A system that is not among them is
        refused, whatever is nested in the configuration. The refusal
        fails every output of the top configuration, because it is an error in
        the structure of the configuration tree (see
        [Error scope](#error-scope)).

        When the option is null, a configuration that is itself
        evaluated per system has its children evaluated for its system
        only, so a home-manager configuration nested in a NixOS
        configuration for `x86_64-linux` is evaluated for
        `x86_64-linux`. Any other configuration passes on the list it
        was given.
      '';
    };

    unsafeCrossChildReferences = lib.mkOption {
      type = lib.types.attrsOf lib.types.bool;
      default = { };
      example = {
        nixos = true;
      };
      description = ''
        This option lets the configurations nested in this
        configuration, however deep, use the settings of the other
        configurations nested in it. A loop between their settings is
        then a Nix infinite recursion. See
        [Sibling settings](../concepts/nested-configurations.md#sibling-settings).

        The option says, by class, whether the configurations of that
        class nested in this configuration, however deep, get the result
        of this configuration's full evaluation, with its children, as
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
        configuration. A loop between them is a Nix infinite recursion,
        which the childless evaluation otherwise rules out.

        A setting through `caisson.forDirectChildren` takes precedence
        over a setting through `caisson.forNearestChildren`, which
        takes precedence over a setting through this option, and
        within a container the nearest parent that sets it wins. This option applies to the configurations
        nested in this configuration however deep. We recommend
        `caisson.forNearestChildren.unsafeCrossChildReferences` or
        `caisson.forDirectChildren.unsafeCrossChildReferences` where
        they cover the configurations that need the full evaluation.
      '';
    };

  };
}
