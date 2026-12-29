# SPDX-License-Identifier: MIT
#
# The package sets of a configuration, their account, and the package
# set placeholder.
{
  final,
  closure-lib,
  h,
}:
let
  inherit (h)
    isUnderPkgSetPlaceholder
    pkgSetPlaceholder
    pkgSetPlaceholderModule
    pkgSetSelectionContext
    selectionLevelAbove
    ;
  inherit (final.caisson-core.functions)
    functionArgs
    setFunctionArgs
    ;
in
{
  # The package sets available to a configuration, by package config
  # name: the package configs its manifest holds, each projected to
  # its set for `system`. `context` names the entry point and `what`
  # the configuration, for the message of a config that builds no
  # set for that system.
  pkgSetsForSystem =
    { context, what }:
    manifest: system:
    builtins.mapAttrs (
      name: config:
      (config.children.nixpkgs.${system} or (throw ''
        ${context}: the package config `${name}` builds no set for ${system},
        which ${what} needs. Add the system to `caisson.nixpkgs.systems`
        in the config's module.
      '')
      ).value
    ) (manifest.pkgSets or { });

  # The package set a configuration runs on: the package set
  # selection that applies to its manifest, applied to the package
  # sets available to it. A selection is a function that receives
  # those sets, as an attribute set by package config name, and
  # returns the set to run on. The `defaultPkgs` argument of a
  # constructor makes a selection for that configuration. The
  # configurations nested in it run on the selected
  # set unless they or a configuration between them select another
  # (`mkModuleConfiguration` records it). A configuration that
  # passes none runs on what the nearest configuration above it
  # selected. Where no configuration from the caisson top down to this
  # configuration selected, it runs on the set named `default`. Every integration
  # whose configurations run on a package set selects it here. An
  # error from the selection, or from the set it gives, names the
  # configuration and the package sets available to it.
  pkgSetOf =
    { context, what }:
    manifest: pkgSets:
    builtins.addErrorContext (pkgSetSelectionContext what pkgSets) (
      if (manifest.defaultPkgs or null) != null then
        manifest.defaultPkgs pkgSets
      else
        pkgSets.default or (throw ''
          ${context}: ${what} runs on the package set named `default`,
          since no configuration from the caisson top down to it selects one, and the
          package sets available here are ${
            if pkgSets == { } then "none" else builtins.concatStringsSep ", " (builtins.attrNames pkgSets)
          }. Declare a package config named `default` with `pkgSets` on mkLib,
          or select a set where a configuration is constructed
          (`defaultPkgs = pkgSets: pkgSets.<name>;`).
        '')
    );

  # The error context of a package set selection: the configuration
  # `what` and the names of the package sets `pkgSets` it selects
  # from.
  pkgSetSelectionContext =
    what: pkgSets:
    "while selecting the package set that ${what} runs on, from the package sets ${
      if pkgSets == { } then "(none)" else builtins.concatStringsSep ", " (builtins.attrNames pkgSets)
    }";

  # Which package config a configuration runs on, as its manifest
  # records it under `pkgSet`. `name` is the name of the package
  # config whose set the selection that applies to `manifest` returns.
  # It is read from the selection applied to `pkgSets` tagged with
  # their names, so it is null where the selection returns a set it
  # builds in another way. `level` is the name path of the
  # configuration that made the selection: the configuration itself
  # when `own` says it was constructed with `defaultPkgs`, else the
  # nearest configuration above that selected for its child
  # configurations. Where no configuration selects,
  # `name` is `default` and `level` is null, as `pkgSetOf` runs the
  # configuration on the set named `default`. `perSystem` says
  # whether the configuration is evaluated per system. A
  # configuration evaluated once for every system runs on no single
  # set, so its `name` is null, and `pkgSets` is not read. `what`
  # names the configuration in the error context of the selection,
  # as it does for `pkgSetOf`.
  pkgSetAccountOf =
    {
      own,
      perSystem,
      what,
    }:
    manifest: pkgSets:
    let
      selection = manifest.defaultPkgs or null;
      tag = "_caissonPkgSetName";
      tagged = builtins.mapAttrs (name: set: set // { ${tag} = name; }) pkgSets;
      selected = builtins.addErrorContext (pkgSetSelectionContext what pkgSets) (selection tagged);
    in
    if selection == null then
      {
        name = if perSystem then "default" else null;
        level = null;
      }
    else
      {
        name =
          if !perSystem then
            null
          else if builtins.isAttrs selected then
            selected.${tag} or null
          else
            null;
        level = if own then final.caisson-core.namePathOf manifest else selectionLevelAbove manifest;
      };

  # The name path of the configuration above `manifest` that made
  # the package set selection that applies to `manifest`: the nearest
  # parent that selects for its child configurations with
  # `caisson.forChildren.defaultPkgs`, or else the level a parent
  # records for the selection it runs on. A system between a configuration
  # and its parent is passed over. Null where no configuration
  # above selects.
  selectionLevelAbove =
    manifest:
    let
      parent = manifest.parent or null;
    in
    if parent == null then
      null
    else if ((parent.forChildren or { }).defaultPkgs or null) != null then
      final.caisson-core.namePathOf parent
    else if parent ? pkgSet then
      parent.pkgSet.level
    else
      selectionLevelAbove parent;

  # A package set that holds `path` alone, a path that no file is
  # under. home-manager and hjem import modules from the path of the
  # package set a configuration runs on (nixpkgs'
  # `nixos/modules/misc/assertions.nix`), so their module lists need
  # that set before any option can be read. The evaluation that
  # caisson reads the nested configurations, the exports and the
  # checks of such a configuration from builds those lists over this
  # set instead (`deferOptionCheckBeside`), so a package set selection
  # that fails fails that configuration alone.
  pkgSetPlaceholder = {
    path = "/caisson-pkg-set-placeholder";
  };

  # `pkgSetPlaceholder` with `lib`, the library of the composition,
  # for an evaluator that builds the evaluation of its modules from
  # the library of the package set it is given (terranix and
  # nixidy). The evaluation with the check off gets this set, and
  # `pkgsArgumentModule` gives its modules the package set of the
  # configuration.
  pkgSetPlaceholderWithLib = lib: pkgSetPlaceholder // { inherit lib; };

  # The module that gives the modules of an evaluation `pkgs` as the
  # module argument `pkgs`, over the set an evaluator gives them,
  # `pkgSetPlaceholderWithLib` in the evaluation with the check off.
  pkgsArgumentModule = pkgs: {
    _file = "caisson:pkgSetPlaceholder";
    _module.args.pkgs = final.mkForce pkgs;
  };

  # True when `module`, a module of a module list built over
  # `pkgSetPlaceholder`, is a file under the path of that set.
  isUnderPkgSetPlaceholder =
    module:
    (builtins.isString module || builtins.isPath module)
    && final.hasPrefix "${pkgSetPlaceholder.path}/" (toString module);

  # The module that stands for a file under the path of
  # `pkgSetPlaceholder`: a module with no options and no definitions.
  # The evaluation it is in has the check of definitions off, so the
  # definitions of the options that the file declares are dropped.
  pkgSetPlaceholderModule = file: {
    _file = toString file;
    key = "caisson:pkgSetPlaceholder:${toString file}";
  };

  # A module list for the evaluation with the check off: `placeholder`,
  # the list built over `pkgSetPlaceholder`, with each file under the
  # path of that set as `pkgSetPlaceholderModule`, and every other
  # module taken from `real`, the list built over the package set of
  # the configuration, at the same position.
  modulesOverPkgSetPlaceholder =
    { real, placeholder }:
    builtins.genList (
      index:
      let
        module = builtins.elemAt placeholder index;
      in
      if isUnderPkgSetPlaceholder module then
        pkgSetPlaceholderModule module
      else
        builtins.elemAt real index
    ) (builtins.length placeholder);

  # The module in the file `file`, with its imports read from the
  # module given the module argument `pkgs` as `pkgSetPlaceholder`
  # (`modulesOverPkgSetPlaceholder`). Everything else of the module
  # reads the arguments it is given. hjem's user module imports a
  # module from the path of `pkgs`.
  moduleOverPkgSetPlaceholder =
    file:
    let
      module = import file;
    in
    {
      _file = toString file;
      key = toString file;
      imports = [
        (setFunctionArgs (
          args:
          let
            imports = (module (args // { pkgs = pkgSetPlaceholder; })).imports or [ ];
          in
          module args
          // {
            imports = builtins.map (
              imported: if isUnderPkgSetPlaceholder imported then pkgSetPlaceholderModule imported else imported
            ) imports;
          }
        ) (functionArgs module))
      ];
    };
}
