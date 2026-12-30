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
# child do not get it. It is read from this configuration's childless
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
        Additions to the default selection of a class for the direct
        child configurations of that class: by class, a function of the lib of such a
        configuration returning registered modules. A direct child that
        passes no `moduleImports` gets every entry named `default`, then
        the additions of `caisson.forChildren.extraDefaultModuleImports`
        of the levels above it, then those of
        `caisson.forNearestChildren.extraDefaultModuleImports`, then
        these. Definitions from several modules are concatenated.

        A direct child is the first configuration below this one on
        each path that is not structural. The additions pass through
        a structural configuration declared here, and through the
        structural configurations nested in it, to the configurations
        declared in them. A structural configuration does not get
        them. What a structural configuration gives its direct
        children through this option follows what it passes on. The
        additions do not pass through a configuration of any other
        integration.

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
        class for the direct child configurations of that class: by
        class, a function of such a configuration's lib that returns
        registered modules. They go to the configurations that get the
        additions of `extraDefaultModuleImports` in this option,
        through structural configurations. Each module is matched by
        its registry key and removed from the default selection as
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
        nixos = [ "rack-a" ];
      };
      description = ''
        Tags added to the default tags of the direct child
        configurations of a class, by class. They go to the
        configurations that get the additions of
        `extraDefaultModuleImports` in this option, through
        structural configurations. A
        configuration constructed with `tags` replaces its default
        tags and does not get them. Definitions from several modules
        are concatenated.
      '';
    };

    excludedDefaultTags = lib.mkOption {
      type = lib.types.attrsOf (lib.types.listOf lib.types.str);
      default = { };
      example = {
        nixos = [ "backed-up" ];
      };
      description = ''
        Tags removed from the default tags of the direct child
        configurations of a class, by class. They go to the
        configurations that get the additions of
        `extraDefaultModuleImports` in this option, through
        structural configurations. Naming a
        tag that the default tags do not hold is not an error.
        Definitions from several modules are concatenated.
      '';
    };

    unsafeCrossChildReferences = lib.mkOption {
      type = lib.types.attrsOf lib.types.bool;
      default = { };
      example = {
        caisson-nixops4-resource = true;
      };
      description = ''
        By class, whether the direct child configurations of that class
        get the result of the full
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
        them is a Nix infinite recursion, which the childless evaluation
        otherwise rules out.

        The setting applies to the same direct children as the
        additions above: it passes through structural configurations,
        and a setting that a structural configuration makes here
        replaces the one passed down to it.

        This setting beats a setting through `caisson.forNearestChildren` or
        `caisson.forChildren`.

        A key is the class of the configurations of an integration of
        the library or of caisson, such as `nixos` or `homeManager`,
        or a class other than generic with a registered module. This
        configuration refuses any other key, with the closest class,
        and the refusal fails the outputs of this configuration alone.
      '';
    };

  };
}
