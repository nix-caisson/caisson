# SPDX-License-Identifier: MIT
#
# What this configuration gives its child configurations and the
# configurations nested deeper in it: additions to the default selection of
# a class, which a configuration gets when it passes no `moduleImports`;
# a default package set, which a configuration runs on when neither it
# nor a configuration between selects another; and the systems that
# configurations evaluated per system are evaluated for. This
# configuration is not among those they are given to. They are read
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
        Additions to the default selection of a class for the
        configurations nested in this configuration: by class, a
        function of the lib of such a configuration returning
        registered modules. A configuration that passes no
        `moduleImports` gets every entry named `default` followed by
        these, those of the levels above it first. A configuration
        that passes `moduleImports` selects its modules itself and
        gets none of them. Definitions from several modules are
        concatenated.

        A configuration of the class gets these additions however many
        configurations lie between it and this configuration.
        `caisson.forNearestChildren.extraDefaultModuleImports` gives
        additions to the nearest configurations of a class alone.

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
        class for the configurations nested in this configuration, at
        any depth: by class, a function of such a configuration's lib
        that returns registered modules. Each module is matched by its
        registry key and removed from the default selection, which
        holds the entries named `default` and the additions that
        `extraDefaultModuleImports` gives in this option,
        `caisson.forNearestChildren`, and `caisson.forDirectChildren`,
        so it never enters the evaluation. Naming a module that the
        default selection does not hold is not an error. A
        configuration that passes `moduleImports` selects its modules
        itself, and a module it adds with `extraModuleImports` is
        imported whether or not it is excluded. Definitions from
        several modules are concatenated.

        A module listed here is a module registered in the
        composition, in the class it is removed for or in the class
        generic. A module with no registry key is refused. The keys
        are classes, as the keys of `extraDefaultModuleImports` are.
      '';
    };

    extraDefaultTags = lib.mkOption {
      type = lib.types.attrsOf (lib.types.listOf lib.types.str);
      default = { };
      example = {
        nixos = [ "office" ];
      };
      description = ''
        Tags added to the default tags of the configurations of a
        class nested in this configuration, at any depth, by class.
        A configuration gets the default tags, then the tags of its
        `extraTags` argument. A configuration constructed with `tags`
        replaces its default tags and does not get these. Each
        declared child records its tags in its declaration
        (`lib.caisson-core.evalManifest.declaration`). Definitions
        from several modules are concatenated. The keys are classes,
        as the keys of `extraDefaultModuleImports` are.
      '';
    };

    excludedDefaultTags = lib.mkOption {
      type = lib.types.attrsOf (lib.types.listOf lib.types.str);
      default = { };
      example = {
        nixos = [ "backed-up" ];
      };
      description = ''
        Tags removed from the default tags of the configurations of
        a class nested in this configuration, at any depth, by class.
        They are removed from the tags that `extraDefaultTags` of
        this option, of `caisson.forNearestChildren`, and of
        `caisson.forDirectChildren` adds. A tag that the
        `extraTags` argument of a configuration adds is kept. Naming
        a tag that the default tags do not hold is not an error.
        Definitions from several modules are concatenated. The keys
        are classes, as the keys of `extraDefaultModuleImports` are.
      '';
    };

    defaultPkgs = lib.mkOption {
      type = lib.types.nullOr (lib.types.functionTo lib.types.raw);
      default = null;
      example = lib.literalExpression "pkgSets: pkgSets.stable";
      description = ''
        The package set that the configurations nested in this
        configuration get by default: a function that receives the
        package sets available to such a configuration, as an attribute
        set by package config name, and returns the set to run on. A
        nested configuration runs on that set unless the nested
        configuration, or a configuration between the two, is
        constructed with `defaultPkgs` or sets this option. This
        configuration runs on the set it was constructed with. When
        null, the nested configurations get the package set
        selection that applies to this configuration.
      '';
    };

    systems = lib.mkOption {
      type = lib.types.nullOr (lib.types.listOf lib.types.str);
      default = null;
      example = [
        "x86_64-linux"
        "aarch64-linux"
      ];
      description = ''
        The systems that the configurations nested in this
        configuration are evaluated for. It applies to configurations that are
        evaluated per system, such as a NixOS configuration or a
        home-manager configuration: each gets an evaluation result for
        each system listed.

        When null, a configuration that is itself evaluated per
        system has its children evaluated for its system only, so a
        home-manager configuration nested in a NixOS configuration for
        x86_64-linux is evaluated for x86_64-linux. Any other
        configuration passes on the list it was given.

        Set it on a NixOS configuration that holds a configuration
        for another architecture, such as an image, or on a
        structural or flake-parts configuration to narrow the systems
        of the configurations nested in that configuration. A
        configuration evaluated per system, such as a NixOS
        configuration, may list any systems. A configuration
        evaluated once, such as a structural or flake-parts
        configuration, may list only systems in force where it is
        declared. caisson-core refuses a system that is not among
        them where the manifest of this configuration records the
        list, whatever is nested in this configuration, and no check
        is published for that system. The refusal is an error in the
        structure of the configuration tree, so it fails every output
        of the caisson top.
      '';
    };

    unsafeCrossChildReferences = lib.mkOption {
      type = lib.types.attrsOf lib.types.bool;
      default = { };
      example = {
        nixos = true;
      };
      description = ''
        By class, whether the configurations of that class nested
        in this configuration, at any depth, get the result of the full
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
        read its `crossChildLevel`. A configuration that the setting
        applies to can refer to the settings of any
        configuration nested in this configuration, and a loop between
        them is a Nix infinite recursion, which the childless
        evaluation otherwise rules out.

        A setting through `caisson.forDirectChildren` beats a setting
        through `caisson.forNearestChildren`, which beats a setting
        here, and within one container the nearest parent that sets it
        wins. A setting here applies to the configurations of the class
        nested in this configuration at any depth, so
        `caisson.forDirectChildren` or `caisson.forNearestChildren`
        usually fits better.

        A key is the class of the configurations of an integration of
        the library or of caisson, such as `nixos` or `homeManager`,
        or a class other than generic with a registered module. This
        configuration refuses any other key, with the closest class,
        and the refusal fails the outputs of this configuration alone.
      '';
    };

  };
}
