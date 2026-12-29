# SPDX-License-Identifier: MIT
#
# What this configuration gives its direct child configurations of a
# class: additions to the default selection of that
# class, and whether they get the result of the full evaluation of
# this configuration. A configuration evaluated per system and declared here
# is a direct child, since a system does not count as a level. Nothing
# here passes through a configuration of another class, and the
# configurations nested in a direct child do not get it. It is
# read from the result of the childless evaluation of this
# configuration. The child configurations are built against that result.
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
