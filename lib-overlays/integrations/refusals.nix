# SPDX-License-Identifier: MIT
#
# Refusal modules, which confine an error to the outputs of the
# configuration that imports them, and the deferred option check.
{
  final,
  closure-lib,
  h,
}:
let
  inherit (h)
    assertionsConfirm
    deferOptionCheck
    deferOptionCheckFollowing
    isCaissonTop
    refusalModuleRaising
    uncheckedModule
    ;
in
{
  /**
    Whether a manifest describes a top configuration.

    `isCaissonTop manifest` is true when `manifest` describes a top
    configuration, or an evaluation result of a top configuration evaluated per system:
    a configuration with no configuration above it. Its parent is null
    or the library manifest, or a system node whose parent is one of
    those. The deferring functions, such as
    [`deferOptionCheck`](lib-caisson-integrations.md#lib.caisson.integrations.deferOptionCheck),
    give a top configuration the evaluation with the check on, and the
    structural integration calls it as well.

    # Inputs

    `manifest`

    : A configuration manifest.

    # Type

    ```
    isCaissonTop :: AttrSet -> Bool
    ```
  */
  isCaissonTop =
    manifest:
    let
      parent = manifest.parent or null;
      above = if (parent.type or null) == "system" then parent.parent or null else parent;
    in
    above == null || (above.type or "lib") == "lib";

  /**
    A configuration as the refusal messages name it.

    `configurationTextOf manifest` names the configuration that
    `manifest` describes by its integration, as a top configuration
    when [`isCaissonTop`](lib-caisson-integrations.md#lib.caisson.integrations.isCaissonTop)
    is true for it, and by its `name` when it has one: "the nixos
    configuration `laptop`", "the hjem top configuration", or "the
    structural top configuration `probe`". A package config gives the
    manifest of the lib with the type `nixpkgs` and the name of the
    package config, so it is named "the package config `default`".

    # Inputs

    `manifest`

    : A configuration manifest.

    # Type

    ```
    configurationTextOf :: AttrSet -> String
    ```
  */
  configurationTextOf =
    manifest:
    let
      named = if manifest ? name && manifest.name != null then " `${toString manifest.name}`" else "";
    in
    if manifest.type == "nixpkgs" && isCaissonTop manifest then
      "the package config${named}"
    else
      "the ${manifest.type} ${if isCaissonTop manifest then "top " else ""}configuration${named}";

  /**
    The module that turns off the check for definitions of options that
    do not exist (`_module.check`) in the evaluation it is added to.

    `uncheckedModule` defines `_module.check` as `false` with
    `mkOverride 0`, so its definition wins over any other, including
    the definition in a
    [`refusalModule`](lib-caisson-integrations.md#lib.caisson.integrations.refusalModule).
    It is a module, not a function.

    # Type

    ```
    uncheckedModule :: Module
    ```
  */
  uncheckedModule = {
    _file = "caisson:deferOptionCheck";
    _module.check = final.mkOverride 0 false;
  };

  /**
    [`deferOptionCheck`](lib-caisson-integrations.md#lib.caisson.integrations.deferOptionCheck)
    for an evaluator whose module list needs the configuration's
    package set.

    home-manager and hjem import modules from the package set's path,
    and their integrations use `deferOptionCheckBeside`.
    `unchecked` is the evaluation of the same modules, with the lists
    built over
    [`pkgSetPlaceholder`](lib-caisson-integrations.md#lib.caisson.integrations.pkgSetPlaceholder)
    and
    [`uncheckedModule`](lib-caisson-integrations.md#lib.caisson.integrations.uncheckedModule)
    added. caisson takes `config`, `options`, and `graph` from
    `unchecked`, so it finds the nested configurations, the exports,
    and the check names without the package set. `value` is
    `evaluation`, and each of its attributes other than `_type`,
    `class`, `extendModules`, `type`, and `graph` is forced after
    `evaluation`'s check passes. A package set selection that fails
    then fails each value taken from it, and not the listing. `confirm`
    is as `deferOptionCheck` returns it. A top configuration gets
    `deferOptionCheck manifest evaluation`, which does not evaluate
    `unchecked`.

    # Inputs

    `manifest`

    : The configuration manifest.

    `unchecked`

    : The evaluation of the modules over the placeholder, with the
      check off.

    `evaluation`

    : The evaluation over the configuration's package set.

    # Type

    ```
    deferOptionCheckBeside ::
      AttrSet
      -> AttrSet
      -> AttrSet
      -> {
        value :: AttrSet;
        config :: AttrSet;
        options :: AttrSet;
        graph :: [AttrSet];
        confirm :: a -> a;
      }
    ```
  */
  deferOptionCheckBeside =
    manifest: unchecked: evaluation:
    let
      afterCheck = builtins.seq evaluation._module;
      kept = [
        "_type"
        "class"
        "extendModules"
        "type"
      ];
    in
    if isCaissonTop manifest then
      deferOptionCheck manifest evaluation
    else
      {
        value = builtins.mapAttrs (
          name: original: if builtins.elem name kept || name == "graph" then original else afterCheck original
        ) evaluation;
        inherit (unchecked) config options graph;
        confirm = value: afterCheck (assertionsConfirm evaluation value);
      };

  /**
    A module that refuses the configuration it is added to. The
    refusal fails that configuration's outputs and does not stop
    caisson from listing the flake's outputs.

    `refusalModule message` defines the check for definitions of
    options that do not exist (`_module.check`) as `throw message`,
    with `mkOverride 50`. That priority is above the default and below
    [`uncheckedModule`](lib-caisson-integrations.md#lib.caisson.integrations.uncheckedModule).
    The evaluation that the configuration publishes runs the check, so
    each value taken from it fails with `message`. The evaluation with
    the check off takes `false` from `uncheckedModule` and never forces
    the error. caisson takes the child configurations, the exports,
    and the checks from that evaluation (see
    [`deferOptionCheck`](lib-caisson-integrations.md#lib.caisson.integrations.deferOptionCheck)).
    caisson refuses a constructor argument this way when it does not
    need the argument to find a flake's outputs, so the refusal fails
    that configuration's outputs alone. Every refusal
    module has the key `caisson.refusal`, so a configuration refused
    twice reports one of the refusals.

    `refusalModule message` is
    [`refusalModuleRaising`](lib-caisson-integrations.md#lib.caisson.integrations.refusalModuleRaising)
    `(throw message)`.

    # Inputs

    `message`

    : The refusal message.

    # Type

    ```
    refusalModule :: String -> Module
    ```
  */
  refusalModule = message: refusalModuleRaising (throw message);

  /**
    A module that refuses a configuration whose modules define the
    `nixpkgs` options that configure a package set, for an integration
    that hands its evaluator the package set caisson selects.

    The options are `nixpkgs.pkgs`, `nixpkgs.config`,
    `nixpkgs.overlays`, `nixpkgs.hostPlatform`,
    `nixpkgs.buildPlatform`, `nixpkgs.localSystem`,
    `nixpkgs.crossSystem`, and `nixpkgs.system`, those of them that the
    evaluation declares. A configuration runs on the package set of a
    package config, so its package set is configured there: a
    definition of one of these options is ignored, conflicts with that
    set, or makes the evaluator build another set.

    The integration defines the options in `defined` at the priority
    of `mkDefault`. The module refuses each definition of one of them
    at a higher priority, such as a plain definition or one under
    `mkForce`, and each definition of another of the options above the
    priority of its default, such as one under `mkDefault`. A
    definition in a file under one of `sources` is not refused. The
    refusal names each option and the files that define it. The module
    evaluates no definition at the priority of the integration or of
    a default, so the package set caisson selects is evaluated only
    where a configuration defines one of the options. An evaluation
    that declares no `nixpkgs` option is not refused.

    The module defines `_module.check`, as a
    [`refusalModule`](lib-caisson-integrations.md#lib.caisson.integrations.refusalModule)
    does, so the refusal fails the outputs of the configuration alone.
    The NixOS, nix-darwin, system-manager, home-manager, and nixvim
    integrations add it to their module lists.

    # Inputs

    Takes an attribute set with these attributes:

    `context` (String; _required_)

    : The prefix of the refusal, such as `"caisson.nixos"`.

    `class` (String; _required_)

    : The module class of the configuration. The module has the key
      `caisson.<class>.nixpkgsOptions`, which names it in the manifest
      history.

    `what` (String; _required_)

    : The configuration, as the refusal names it, such as
      ``"the NixOS configuration `laptop` for x86_64-linux"``.

    `manifest` (AttrSet; _required_)

    : The configuration's manifest, which names the inline module of
      the configuration
      ([`inlineModuleFile`](lib-caisson-integrations.md#lib.caisson.integrations.inlineModuleFile))
      for a definition without a file.

    `defined` ([String]; default `[ ]`)

    : The options among these that the integration defines at the
      priority of `mkDefault`, by their names under `nixpkgs`, such as
      `"pkgs"`.

    `sources` ([Path | String]; default `[ ]`)

    : The source trees of the ecosystem, whose modules and entry
      points define these options themselves, such as the `nixpkgs.system`
      that NixOS' `eval-config.nix` defines.

    # Type

    ```
    nixpkgsOptionsRefusalModule ::
      {
        context :: String;
        class :: String;
        what :: String;
        manifest :: AttrSet;
        defined? :: [String];
        sources? :: [Path | String];
      }
      -> Module
    ```
  */
  nixpkgsOptionsRefusalModule =
    {
      context,
      class,
      what,
      manifest,
      defined ? [ ],
      sources ? [ ],
    }:
    {
      key = "caisson.${class}.nixpkgsOptions";
      _file = "caisson:nixpkgsOptions";
      imports = [
        (
          { options, ... }:
          let
            names = [
              "pkgs"
              "config"
              "overlays"
              "hostPlatform"
              "buildPlatform"
              "localSystem"
              "crossSystem"
              "system"
            ];
            declared = options.nixpkgs or { };
            isAccepted =
              file: builtins.any (source: final.hasPrefix "${toString source}/" file) sources;
            showFile =
              file:
              if file != "<unknown-file>" then
                final.caisson.integrations.showDefinitionFile file
              else
                final.caisson.integrations.inlineModuleFile manifest;
            # The priority above which a definition of the option `name`
            # is refused: that of `mkDefault` for an option the
            # integration defines, and that of a default for the others.
            # `highestPrio` needs no value of a definition. The
            # definitions themselves are taken only above this priority,
            # since taking them evaluates the value of each definition
            # at the highest priority: the package set caisson selects,
            # or a default that needs another option with no value,
            # such as the `nixpkgs.buildPlatform` of NixOS, whose
            # default is `nixpkgs.hostPlatform`.
            priorityOf =
              name:
              if builtins.elem name defined then
                (final.mkDefault null).priority
              else
                (final.mkOptionDefault null).priority;
            refusedOf =
              name:
              let
                option = declared.${name} or null;
                refused =
                  if final.isOption option && option.highestPrio < priorityOf name then
                    final.unique (
                      builtins.filter (file: !isAccepted file) (
                        builtins.map (definition: toString definition.file) option.definitionsWithLocations
                      )
                    )
                  else
                    [ ];
              in
              if refused == [ ] then
                [ ]
              else
                [ "- `nixpkgs.${name}`, in ${final.concatMapStringsSep ", " showFile refused}" ];
            refused = builtins.concatMap refusedOf names;
          in
          {
            config._module.check =
              final.mkIf (refused != [ ])
                (refusalModuleRaising (throw ''
                  ${context}: ${what} defines options of `nixpkgs` that configure its package set:
                  ${builtins.concatStringsSep "\n" refused}
                  The configuration runs on the package set of a package config, which caisson
                  selects, so caisson refuses these definitions. Change the package config
                  instead: its overlays, its `config`, and its systems. Select another package
                  config with `defaultPkgs`.
                ''))._module.check;
          }
        )
      ];
    };

  /**
    [`refusalModule`](lib-caisson-integrations.md#lib.caisson.integrations.refusalModule)
    for an error that is raised when a value is evaluated.

    `refusalModuleRaising error` is a refusal module whose refusal is
    the error that evaluating `error` raises, such as a registry entry
    that throws when it is forced.

    # Inputs

    `error`

    : A value whose evaluation raises the refusal.

    # Type

    ```
    refusalModuleRaising :: a -> Module
    ```
  */
  refusalModuleRaising = error: {
    key = "caisson.refusal";
    _file = "caisson:refusal";
    _module.check = final.mkOverride 50 error;
  };

  /**
    Whether a value is a module that
    [`refusalModule`](lib-caisson-integrations.md#lib.caisson.integrations.refusalModule)
    or
    [`refusalModuleRaising`](lib-caisson-integrations.md#lib.caisson.integrations.refusalModuleRaising)
    made: an attribute set with the key `caisson.refusal`.

    # Inputs

    `module`

    : The value to test.

    # Type

    ```
    isRefusalModule :: a -> Bool
    ```
  */
  isRefusalModule = module: builtins.isAttrs module && (module.key or null) == "caisson.refusal";

  /**
    The error of a refusal module, raised.

    `raiseRefusal module` evaluates the error of a module that
    [`refusalModule`](lib-caisson-integrations.md#lib.caisson.integrations.refusalModule)
    or
    [`refusalModuleRaising`](lib-caisson-integrations.md#lib.caisson.integrations.refusalModuleRaising)
    made, for a caller that has the module and raises the refusal
    itself.

    # Inputs

    `module`

    : A refusal module.

    # Type

    ```
    raiseRefusal :: Module -> a
    ```
  */
  raiseRefusal = module: module._module.check.content;

  /**
    [`deferOptionCheck`](lib-caisson-integrations.md#lib.caisson.integrations.deferOptionCheck)
    for an integration whose upstream entry point returns a result
    built from its module evaluation, but not the evaluation, so the
    evaluation cannot be extended.

    The terranix and nixidy integrations use `deferOptionCheckOf`.
    `evaluate` takes a list of modules, and returns what the entry
    point returns for the configuration's modules with those added.
    `checked` is `evaluate [ ]`, which the integration publishes. `unchecked` is `evaluate [ uncheckedModule ]`, which the
    integration takes the caisson options from (see
    [`uncheckedModule`](lib-caisson-integrations.md#lib.caisson.integrations.uncheckedModule)).
    Each is evaluated when it is forced. A top configuration gets `checked` as
    both. The entry point decides which use of `checked` checks the
    definitions and the assertions. So the integration returns
    `confirm` to `mkModuleConfiguration` itself, from a use of
    `checked` that does.

    # Inputs

    `manifest`

    : The configuration manifest.

    `evaluate`

    : A function from a list of modules to what the entry point
      returns with those modules added.

    # Type

    ```
    deferOptionCheckOf ::
      AttrSet
      -> ([Module] -> a)
      -> {
        checked :: a;
        unchecked :: a;
      }
    ```
  */
  deferOptionCheckOf =
    manifest: evaluate:
    let
      checked = evaluate [ ];
    in
    {
      inherit checked;
      unchecked = if isCaissonTop manifest then checked else evaluate [ uncheckedModule ];
    };

  # Why the check is deferred: the module system checks the
  # definitions of an evaluation whenever its `config` or `options`
  # is forced. caisson forces those of each configuration it evaluates
  # to find the outputs of a flake, so without `deferOptionCheck` one
  # misspelled option in one configuration fails every output.
  # The check of `evaluation` merges its option tree and forces no
  # option value. Nothing else of `evaluation` is evaluated.
  #
  # This keeps a misspelled option or a failed assertion confined
  # to its configuration. An error in the structure of the
  # configuration tree fails every output of the top configuration. The
  # output names of a top configuration include the outputs of the
  # configurations nested in it, and Nix needs every name of an
  # attribute set before it returns any of them. A missing import or
  # a missing file is such an error. A refused
  # `caisson.forChildren.systems` (`checkedChildSystems` in caisson-core)
  # is one, and so is a missing ecosystem source
  # (`resolveEcosystemSrc`). A constructor called with an argument
  # its pattern does not name is one: Nix refuses the call, so there
  # is no configuration to take the integration, the systems, or the
  # children from, as in `mkConfiguration { system = "x86_64-linux"; }`.
  # A `caisson.exported.<integration>` selector that fails is one,
  # since what it returns names the exported configurations, as in
  # `caisson.exported.nixos = _: throw "no";`.
  #
  # A refused argument that caisson does not need to find the
  # outputs is confined as a misspelled option is: the
  # configuration is evaluated without it, and a `refusalModule`
  # fails the check of the evaluation with the refusal. These are
  # refused this way: special arguments that name one caisson
  # supplies (`ecosystemSpecialArgsOf`), a selection that is not a
  # function or returns no list (`shapedSelection`), a selection or
  # an addition that holds a module of another class
  # (`appliedSelection`), an inline module in a default selection
  # (`defaultSelectionOf`) or in an exclusion
  # (`excludedSelectionOf`), a tag argument that is not a list of
  # strings (`tagArgumentRefusalsOf`), a configuration with no module
  # (`configModuleOf`), the `overlays` of a system-manager
  # configuration, and a colmena node whose package set is not one.
  #
  # A package set that fails is not needed to find the outputs
  # either: the options of a configuration take the package set as
  # a module argument, which caisson forces no option through. An
  # evaluator whose module list imports modules from the path of the
  # package set builds that list over a placeholder in the
  # evaluation with the check off (`deferOptionCheckBeside`). An
  # evaluator that evaluates the modules on the library of the
  # package set gets the library of the composition in a placeholder
  # set there (`pkgSetPlaceholderWithLib`).
  #
  # An ecosystem source that is not of its ecosystem, and an
  # `ecosystemSrc` that is not a function (`ecosystemSrcRefusalOf`),
  # fail the configuration that uses them and nothing beside it
  # (`mkModuleConfiguration`). So does the `ecosystemSrc` of a
  # home-manager configuration that names a home-manager other than
  # the declared one, which the account of its source carries as its
  # refusal. A top configuration with no name, with configurations
  # registered for its integration, is refused (`configModuleOf`),
  # and so fails every output, as every refusal of a top configuration does. A configuration
  # of one integration declared under another (`configurationTypeOf`)
  # is a structure error, and so is a colmena hive whose nodes cannot
  # be evaluated, and a NixOps4 member that is both a resource and a
  # composite.
  #
  # A top configuration has nothing beside it to keep from failing, since
  # every output is taken from it, so the evaluation of a top configuration
  # is returned as it is and evaluated once.

  /**
    A module evaluation that checks for definitions of options that do
    not exist when its value or one of its checks is forced, and not when
    caisson lists its nested configurations, its exports, or its check
    names. So caisson lists the checks and nested configurations of a
    configuration that misspells an option, and the misspelling fails
    the checks, not the listing.

    `deferOptionCheck` takes a configuration manifest and the
    `lib.evalModules` result for it. That result may also be a result
    built on it that keeps its `extendModules`, such as what NixOS'
    eval-config returns. The function evaluates the modules once more
    with the check (`_module.check`) off, and returns:

    - `value`, the evaluation with each attribute taken from the
      evaluation with the check off, after `evaluation`'s check
      passes. `_type`, `class`, `extendModules`, and `type` are taken
      from `evaluation`, so an extension of `value` is checked.
      `graph` is taken without the check, since the import graph
      contains no option values. An attribute that the extension
      lacks, which an `evalModules` wrapper may add to its result
      alone, is taken from `evaluation`.
    - `config`, `options`, and `graph`, taken from the evaluation with
      the check off. `mkModuleConfiguration` uses them.
    - `confirm`, a function that returns its argument when the check
      passes and every assertion of the evaluation holds, and fails
      with the error otherwise. The assertions are the entries of the
      option `assertions`, as NixOS, home-manager, nix-darwin, and
      system-manager declare it. `mkModuleConfiguration` passes each
      configuration check's derivation through it, so a check
      fails where the configuration fails, while its name is taken from
      the evaluation with the check off.

    These are what `evaluate` in `mkModuleConfiguration` returns. For
    a top configuration, `deferOptionCheck` returns the evaluation with the
    check on. `deferOptionCheck manifest` is
    `deferOptionCheckFollowing manifest (_: [ ])`.

    # Inputs

    `manifest`

    : The configuration manifest.

    `evaluation`

    : What `evalModules` returns for the configuration.

    # Type

    ```
    deferOptionCheck ::
      AttrSet
      -> AttrSet
      -> {
        value :: AttrSet;
        config :: AttrSet;
        options :: AttrSet;
        graph :: [AttrSet];
        confirm :: a -> a;
      }
    ```
  */
  deferOptionCheck = manifest: deferOptionCheckFollowing manifest (_: [ ]);

  /**
    [`deferOptionCheck`](lib-caisson-integrations.md#lib.caisson.integrations.deferOptionCheck)
    for an evaluation that contains separate module evaluations.

    Each inner evaluation's `_module.check` follows the outer
    evaluation's `_module.check`. The `perSystem` evaluations in a
    flake-parts or structural configuration are such evaluations.
    `following` takes the outer `config` and returns each inner
    evaluation's `config`. With the check off, they are
    evaluated without their check too, so the check names they declare and
    the outputs they define are evaluated where one of them defines an
    option that does not exist. Each attribute in `value`, and the
    argument to `confirm`, is forced after each of their checks passes
    in `evaluation`. A top configuration is evaluated with the check on, and
    evaluates them with their check.

    # Inputs

    `manifest`

    : The configuration manifest.

    `following`

    : A function from the outer `config` to each inner evaluation's
      `config`.

    `evaluation`

    : What `evalModules` returns for the configuration.

    # Type

    ```
    deferOptionCheckFollowing ::
      AttrSet
      -> (AttrSet -> [AttrSet])
      -> AttrSet
      -> {
        value :: AttrSet;
        config :: AttrSet;
        options :: AttrSet;
        graph :: [AttrSet];
        confirm :: a -> a;
      }
    ```
  */
  deferOptionCheckFollowing =
    manifest: following: evaluation:
    let
      isTop = isCaissonTop manifest;
      unchecked = evaluation.extendModules {
        modules = [ uncheckedModule ];
      };
      afterCheck =
        value:
        builtins.seq evaluation._module (
          builtins.foldl' (returned: nested: builtins.seq nested returned) value (following evaluation.config)
        );
      kept = [
        "_type"
        "class"
        "extendModules"
        "type"
      ];
    in
    if isTop then
      {
        value = evaluation;
        inherit (evaluation) config options graph;
        confirm = value: builtins.seq evaluation._module (assertionsConfirm evaluation value);
      }
    else
      {
        value = builtins.mapAttrs (
          name: original:
          if builtins.elem name kept then
            original
          else if name == "graph" then
            unchecked.graph
          else
            afterCheck (unchecked.${name} or original)
        ) evaluation;
        inherit (unchecked) config options graph;
        confirm = value: afterCheck (assertionsConfirm unchecked value);
      };

  # A function that returns `value` when every assertion of the
  # module evaluation `evaluation` holds, and fails with the
  # messages of those that do not hold. The assertions are the
  # entries of the option `assertions`, each
  # `{ assertion; message; }`, as NixOS, home-manager, nix-darwin
  # and system-manager declare it. An evaluation that declares no
  # option `assertions` has none.
  assertionsConfirm =
    evaluation: value:
    let
      failed = builtins.filter (entry: !entry.assertion) evaluation.config.assertions;
    in
    if !(evaluation.options ? assertions) || failed == [ ] then
      value
    else
      throw ''

        Failed assertions:
        ${builtins.concatStringsSep "\n" (builtins.map (entry: "- ${entry.message}") failed)}'';
}
