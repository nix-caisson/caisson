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
  /**
    The package sets available to an evaluation, by package config
    name.

    `pkgSetsForSystem` returns the package configs in the manifest's
    `pkgSets`, each as its package set for `system`. A package config that
    builds no package set for `system` fails only when the
    configuration selects it or uses it by name. Its error opens with
    `context` and names the configuration `what`.
    [`pkgSetOf`](lib-caisson-integrations.md#lib.caisson.integrations.pkgSetOf)
    selects from these sets.

    # Inputs

    The first argument is an attribute set with these attributes:

    `context` (String; _required_)

    : The integration, as `caisson.<namespace>`, which opens the error.

    `what` (String; _required_)

    : The configuration being evaluated, which the error names.

    The second and third arguments:

    `manifest`

    : The configuration manifest, whose `pkgSets` contains the package
      configs.

    `system`

    : The system that the configuration is evaluated for.

    # Type

    ```
    pkgSetsForSystem ::
      {
        context :: String;
        what :: String;
      }
      -> AttrSet
      -> String
      -> AttrSet
    ```

    # Examples

    With `context = "caisson.nixos"` and
    ``what = "the NixOS configuration `builder-arm` for aarch64-linux"``,
    a package config `cuda` that builds no set for `aarch64-linux`
    fails with this message when it is forced:

    ```
    caisson.nixos: the package config `cuda` builds no set for
    aarch64-linux, which the NixOS configuration `builder-arm` for
    aarch64-linux needs. Add the system to `caisson.nixpkgs.systems` in the
    config's module.
    ```
  */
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

  /**
    The package set that a configuration runs on. It is the same for
    each integration whose configurations run on a package set.

    A configuration selects its package set when it is constructed,
    with the `defaultPkgs` argument. The argument is a function of the
    package sets available where the configuration is declared. The
    function receives them by package config name, each for the
    evaluation system, and returns the set to run on.

    A selection applies to the configuration that makes it. It also
    applies to each configuration nested in that configuration that
    selects no package set, through configurations of any integration.
    A configuration that selects no package set runs on what the
    nearest configuration above it selected. A module in a
    configuration can select for the nested configurations, and not
    for the configuration itself, with the
    `caisson.forChildren.defaultPkgs` option. When no configuration
    from the top configuration down selects, a configuration runs on the
    package set named `default`. A composition that declares no
    `default` and selects nothing gets an error that says so, and
    lists the package sets available. An error from the selection, or
    from the set it gives, names the configuration and the package
    sets available to it.

    Modules in a configuration can also use any available package set
    by name, from `lib.caisson.nixpkgs.pkgSets.<name>`, the package
    config manifest. Its package set for a system is
    `.children.nixpkgs.<system>.value`.

    `pkgSetOf` applies the package set selection that the manifest
    records to the package sets that
    [`pkgSetsForSystem`](lib-caisson-integrations.md#lib.caisson.integrations.pkgSetsForSystem)
    gives. That selection is `defaultPkgs`, which
    `mkModuleConfiguration` records from the argument. caisson passes
    it to the nested configurations, unless they select another. Each
    integration whose configurations run on a package set takes
    `defaultPkgs`, as the integration sections of the
    [Library Reference](lib.md#integration-namespaces) list. In a
    flake, it selects `pkgs` in `perSystem`. A structural
    configuration runs on no package set, and its `defaultPkgs`
    selects for its nested configurations.

    # Inputs

    The first argument is an attribute set with these attributes:

    `context` (String; _required_)

    : The integration, as `caisson.<namespace>`, which opens the errors.

    `what` (String; _required_)

    : The configuration being evaluated, which the errors name.

    The second and third arguments:

    `manifest`

    : The configuration manifest, whose `defaultPkgs` is the selection
      that applies.

    `pkgSets`

    : The available package sets by package config name.

    # Type

    ```
    pkgSetOf ::
      {
        context :: String;
        what :: String;
      }
      -> AttrSet
      -> AttrSet
      -> AttrSet
    ```

    # Examples

    The NixOS configuration registered as `configs/nixos/laptop` runs
    on the set that the package config `stable` builds:

    ```nix
    caisson.children.nixos.laptop = lib.caisson.nixos.mkConfiguration {
      defaultPkgs = pkgSets: pkgSets.stable;
    };
    ```
  */
  pkgSetOf =
    { context, what }:
    manifest: pkgSets:
    builtins.addErrorContext (pkgSetSelectionContext what pkgSets) (
      if (manifest.defaultPkgs or null) != null then
        manifest.defaultPkgs pkgSets
      else
        pkgSets.default or (throw ''
          ${context}: ${what} runs on the package set named `default`,
          since no configuration from the top configuration down to it selects one, and the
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

  /**
    Which package config a configuration runs on, and which
    configuration selected it. Each configuration manifest records it
    as `pkgSet`.

    The account has these attributes:

    - `name` names the package config whose package set the selection
      returns. It is found by applying the selection to the available
      package sets, each tagged with its name. So it is null where the
      selection returns a package set that it builds in another way.
    - `level` is the name path to the configuration that made the
      selection. That is the configuration itself, when `own` says it
      was constructed with `defaultPkgs`. Otherwise it is the nearest
      configuration above that selected for its nested configurations,
      with the `defaultPkgs` it was constructed with or with
      `caisson.forChildren.defaultPkgs`. A system between a
      configuration and its parent is passed over.

    The top configuration has the empty name path, `[ ]`. When no
    configuration selects, `level` is null, and `name` is `default`,
    as [`pkgSetOf`](lib-caisson-integrations.md#lib.caisson.integrations.pkgSetOf)
    runs the configuration on the set named `default`.

    A configuration evaluated once for all systems, such as a
    structural configuration or a flake, runs on no single package
    set. Its `name` is null, and `pkgSets` is not forced. Its `level`
    says which configuration selected for its nested configurations.

    # Inputs

    The first argument is an attribute set with these attributes:

    `own` (Bool; _required_)

    : Whether the configuration was constructed with `defaultPkgs`.

    `perSystem` (Bool; _required_)

    : Whether the configuration is evaluated per system.

    `what` (String; _required_)

    : The configuration, which the selection's error context names, as
      it does for `pkgSetOf`.

    The second and third arguments:

    `manifest`

    : The configuration manifest.

    `pkgSets`

    : The available package sets by package config name.

    # Type

    ```
    pkgSetAccountOf ::
      {
        own :: Bool;
        perSystem :: Bool;
        what :: String;
      }
      -> AttrSet
      -> AttrSet
      -> {
        name :: Null | String;
        level :: Null | [AttrSet];
      }
    ```

    # Examples

    A NixOS configuration nested in a structural configuration `group`
    that selects `pkgSets: pkgSets.other` records:

    ```nix
    {
      name = "other";
      level = [
        {
          type = "structural";
          name = "group";
        }
      ];
    }
    ```
  */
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

  /**
    A package set whose only attribute is `path`,
    `/caisson-pkg-set-placeholder`, a path that no file is under.

    home-manager and hjem import modules from the path of the package
    set that a configuration runs on, such as nixpkgs'
    `nixos/modules/misc/assertions.nix`. So their module lists need
    that set before any option can be evaluated. The evaluation with the
    check off builds those lists over this set instead
    ([`deferOptionCheckBeside`](lib-caisson-integrations.md#lib.caisson.integrations.deferOptionCheckBeside)).
    caisson takes such a configuration's nested configurations,
    exports, and checks from that evaluation, so a package
    set selection that fails fails that configuration alone.
    `pkgSetPlaceholder` is an attribute set, not a function.

    # Type

    ```
    pkgSetPlaceholder :: { path :: String; }
    ```
  */
  pkgSetPlaceholder = {
    path = "/caisson-pkg-set-placeholder";
  };

  /**
    [`pkgSetPlaceholder`](lib-caisson-integrations.md#lib.caisson.integrations.pkgSetPlaceholder)
    with `lib`, the composed library.

    It is for an evaluator that builds its module evaluation from the
    library of the package set it is given, as terranix and nixidy do.
    The evaluation with the check off gets this set. The configuration's
    package set comes to the modules through
    [`pkgsArgumentModule`](lib-caisson-integrations.md#lib.caisson.integrations.pkgsArgumentModule)
    in terranix, and through the special argument `pkgs` in nixidy.

    # Inputs

    `lib`

    : The composed library.

    # Type

    ```
    pkgSetPlaceholderWithLib ::
      Lib
      -> {
        path :: String;
        lib :: Lib;
      }
    ```
  */
  pkgSetPlaceholderWithLib = lib: pkgSetPlaceholder // { inherit lib; };

  /**
    The module that gives an evaluation's modules a package set as the
    module argument `pkgs`.

    `pkgsArgumentModule pkgs` defines `_module.args.pkgs` as `pkgs`,
    with `mkForce`, over the set that the evaluator gives them, which
    is
    [`pkgSetPlaceholderWithLib`](lib-caisson-integrations.md#lib.caisson.integrations.pkgSetPlaceholderWithLib)
    in the evaluation with the check off. The terranix integration
    adds it so that its modules get the configuration's package set.
    The nixidy integration gives its modules that set as the special
    argument `pkgs`.

    # Inputs

    `pkgs`

    : The configuration's package set.

    # Type

    ```
    pkgsArgumentModule :: AttrSet -> Module
    ```
  */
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

  /**
    The module list for the evaluation with the check off, built over
    [`pkgSetPlaceholder`](lib-caisson-integrations.md#lib.caisson.integrations.pkgSetPlaceholder).

    Each file in `placeholder` under the placeholder path becomes a
    module with no options and no definitions. Every other module is
    taken from `real`, from the same position. The evaluation has the
    check off, so it drops the definitions of the options that such a
    file declares. The home-manager integration builds its list this
    way.

    # Inputs

    Takes an attribute set with these attributes:

    `real` ([Module]; _required_)

    : The list built over the configuration's package set.

    `placeholder` ([Module]; _required_)

    : The list built over `pkgSetPlaceholder`, with the modules in the
      same order as `real`.

    # Type

    ```
    modulesOverPkgSetPlaceholder ::
      {
        real :: [Module];
        placeholder :: [Module];
      }
      -> [Module]
    ```
  */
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

  /**
    The module in a file, with its imports taken from the module called
    with
    [`pkgSetPlaceholder`](lib-caisson-integrations.md#lib.caisson.integrations.pkgSetPlaceholder)
    as `pkgs`.

    Each import under the placeholder path becomes a module with no
    options and no definitions, as in
    [`modulesOverPkgSetPlaceholder`](lib-caisson-integrations.md#lib.caisson.integrations.modulesOverPkgSetPlaceholder).
    Everything else in the module gets the arguments it is given.
    hjem's user module imports a module from the path of `pkgs`, and
    the hjem integration imports it this way.

    # Inputs

    `file`

    : The file of the module.

    # Type

    ```
    moduleOverPkgSetPlaceholder :: Path -> Module
    ```
  */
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
