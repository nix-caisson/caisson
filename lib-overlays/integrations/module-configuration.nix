# SPDX-License-Identifier: MIT
#
# `mkModuleConfiguration`: a configuration that is a module evaluation,
# from the evaluator step of an integration.
{
  final,
  closure-lib,
  h,
}:
let
  inherit (h)
    additionsOf
    assertionsConfirm
    categoriesUnion
    checkDeclarationsOf
    checksOf
    checksOfConfiguration
    childDeclarationsOf
    childrenCodeOf
    configurationTextOf
    declarationEventsOf
    declarationsConfirm
    definitionCodeOf
    dependencyRecordOf
    ecosystemAccountOf
    evaluatorArgsAccountOf
    namespacesOf
    pkgSetAccountOf
    pkgSetOf
    pkgSetsForSystem
    positionOf
    registriesCheckOf
    registryEntriesOf
    rootChecksOf
    select
    selectionAccountOf
    showCode
    tagEntriesOf
    tagsOf
    uncheckedModule
    ;
  inherit (final.caisson-core.lists) last;
  inherit (final.caisson-core.attrsets) genAttrs;
in
{
  # The record is built by `additionsOf` and `tagEntriesOf` (what the
  # modules give the children), `tagsOf`, `childDeclarationsOf`,
  # `checksOfConfiguration`, `evaluationCheckFor`,
  # `registriesCheckOf`, `registryEntriesOf`, `evaluatorArgsAccountOf`,
  # and `dependencyRecordOf`.
  /**
    A configuration that caisson evaluates with the module system,
    from the step of an integration that calls its evaluator.

    An integration whose tool uses the module system describes its
    configurations with `mkModuleConfiguration`. The guide
    [Writing an integration](../guides/writing-an-integration.md#mkmoduleconfiguration)
    walks through one. Structural, flake-parts, nixos, and
    nixos-minimal configurations are built with
    [`frameworkModules`](lib-caisson-integrations.md#lib.caisson.integrations.frameworkModules)
    and `mkModuleConfiguration`.

    `type`, `perSystem`, `system`, and `structural` are what
    [`lib.caisson.mkConfiguration`](lib-caisson.md#lib.caisson.mkConfiguration)
    takes. `evaluate` takes the `{ lib, manifest }` for the current
    evaluation, which is the childless or the full evaluation, and
    returns the evaluation result. An `evaluate` whose pattern names
    `crossChildFull` also receives the configuration's full manifest
    where the configuration sets
    `unsafeCrossChildReferences` for some class, and null elsewhere.
    caisson takes the checks, the check
    categories, the check stages, the child configurations, and the
    additions for the child configurations from the options under
    `caisson`. A configuration whose `evaluate` returns no options
    under `caisson` is refused.

    ## What `evaluate` returns

    - `value` is the evaluation result as the evaluator returned it.
    - `outputs` contains the references into that result that the
      integration declares.
    - `config` says where the evaluated options are, when that is not
      `value.config`. `options` says where the options themselves are,
      when that is not `value.options`.
    - `confirm` is a function that returns its argument or fails. It
      fails unless the configuration passes the option definition
      check and its assertions pass. caisson passes the derivation for
      every check of the configuration through it. These are the
      default checks that `checks` returns, the checks in
      `caisson.checks`, the checks under `perSystem`, the `registries`
      check of a top configuration, the checks of a test top configuration, and
      the `evaluation` check. A misspelled option, a failed assertion,
      or a refused argument then fails every check the configuration
      has. The check names are evaluated without the check. An integration
      that takes `config` from an evaluation with the check turned off
      returns `confirm`, as
      [`deferOptionCheck`](lib-caisson-integrations.md#lib.caisson.integrations.deferOptionCheck)
      returns it. An integration whose `value` is the result of
      `lib.evalModules`, evaluated with the check on, can leave `confirm`
      out. The check on `value` and the entries in its `assertions`
      option then decide. caisson evaluates the options under `caisson` in
      each configuration of that integration with the check on. A
      refusal or a misspelled option in any such configuration fails
      every output of the top configuration it is nested in, unless the
      configuration is a deferred configuration or is nested in a
      deferred configuration, which the top configuration does not evaluate.
    - `modules` is the list of modules that the evaluator received, in
      that order. The builder records a `declaration` event in the
      manifest history for each element (see
      [`manifest`](lib.md#manifest)). Where the evaluator receives the
      ecosystem module list, the list contains an
      [`ecosystemUnit`](lib-caisson-integrations.md#lib.caisson.integrations.ecosystemUnit)
      in place of those modules, so the module list is a single event.
      [`inEcosystem`](lib-caisson-integrations.md#lib.caisson.integrations.inEcosystem)
      makes those units for an integration whose list names ecosystem
      modules by their files. Where `ecosystemArgs` replaces the
      module list of the evaluator, `modules` holds the list that
      `ecosystemArgs` gives
      ([`evaluatedModulesOf`](lib-caisson-integrations.md#lib.caisson.integrations.evaluatedModulesOf)).
    - `children` contains the children of an integration whose
      evaluation finalizes them itself, by integration and then name.
      They are then the children of the configuration, in place of the
      value of `caisson.children.<integration>`. A deferred configuration
      finalizes its nested deferred configurations this way, each with
      its part of the args that the deferred configuration was given.
    - `argsNeeded` and `discoverArgs` are the args that a deferred
      configuration takes and the function of `{ system }` that
      returns the program which finds them, or null. The manifest
      records both, as
      [Deferred configurations](lib.md#deferred-configurations)
      describes them. A configuration whose `evaluate` returns neither
      takes no args.
    - `ecosystems` contains the account of each ecosystem source that
      the integration resolved, by name. The manifest records them in
      `ecosystems`. When an account's `refusal` is not null, the
      configuration is refused: its value, its outputs, and its checks
      fail with that refusal, and the manifest records it as `refusal`,
      which is null for a configuration that is not refused. A
      configuration with no source for the
      ecosystem its evaluator comes from is refused this way, as is a
      configuration whose source lacks what the integration uses.
    - `checkDeclarations` contains the declarations of
      `caisson.checks` by system, for an integration whose checks are
      declared for several systems, as the structural and flake-parts
      integrations take them from `perSystem`. Without it, caisson
      evaluates `caisson.checks` for the evaluation result's system.
    - `graph` is the import graph of the modules, when that is not
      `value.graph`. caisson takes the registry entries that the
      configuration evaluated from it. With a null graph, the manifest
      records no registry entries.
    - `events` lists further `declaration` events, recorded after
      those of `modules`, for modules that the evaluator evaluates
      inside a module of the configuration. The nixos-test integration
      records each test node's modules this way.

    ## Children and exports

    The configuration can declare child configurations of any
    integration. The configurations that its modules declare under
    `caisson.children.<integration>` are its children. Its `exports`
    output is `caisson.exports`. That attribute set contains the
    registry entries that the selectors in the configuration choose.
    It contains the nested configurations that the configuration
    exports. It also contains the checks that `caisson.exportedChecks`
    selects from the configuration and from the configurations nested in it. What its
    modules define under `caisson.forChildren`,
    `caisson.forNearestChildren`, and `caisson.forDirectChildren` is
    what it gives its nested configurations (see
    [`lib.caisson.mkConfiguration`](lib-caisson.md#lib.caisson.mkConfiguration)).

    ## The declaration

    The manifest records the evaluation's inputs as `declaration`: the
    name, the type, the system, `args`, `tags`, `moduleImports`,
    `ecosystems`, and `pkgSet`. `args` contains the arguments the
    configuration was constructed with, and it is `{ }` when
    `selection` is null. `tags` lists the configuration's tags,
    sorted, each once. The default tags are those the configurations
    above add with `extraDefaultTags` under `caisson.forChildren`,
    `caisson.forNearestChildren`, and `caisson.forDirectChildren`,
    less those they exclude with `excludedDefaultTags` and those the
    `excludedDefaultTags` argument lists. The `tags` argument replaces
    the default tags, and the `extraTags` argument adds to the tags. A `tags`, `extraTags`, or
    `excludedDefaultTags` argument that is not a list of strings is
    refused, and forcing `tags` fails with the refusal.
    `moduleImports` is the account that
    [`selectionAccountOf`](lib-caisson-integrations.md#lib.caisson.integrations.selectionAccountOf)
    returns, and `ecosystems` and `pkgSet` are the manifest fields of those
    names. Forcing the declaration evaluates none of the
    configuration's modules.

    The manifest records the declarations of the child configurations
    as `childDeclarations`, by integration and then name, in the shape
    of `children`. A child evaluated per system has
    its declaration by system. A child declared as a deferred
    configuration, and a child whose manifest records no declaration,
    has null. caisson finalizes
    each child from the definitions of
    `caisson.children.<integration>` and forces only its declaration,
    so the childless evaluation records `childDeclarations` too, and
    forcing it evaluates no child. The configuration's full evaluation
    has it as `lib.caisson.evalManifest.childDeclarations`. A child
    gets its declaration as `lib.caisson.evalManifest.declaration`,
    and the declarations of its siblings from its parent, the
    childless manifest:
    `lib.caisson.evalManifest.parent.childDeclarations`, or
    `lib.caisson.evalManifest.parent.directParent.childDeclarations`
    for a child evaluated per system, whose parent is a system.

    ## Checks

    `checks` returns the default checks, by name, for an evaluation
    result that has a system. An evaluation result that has no system
    has no default checks. Each check is
    `{ derivation; category; description; }`: the check's derivation
    for that system, the name of a check category, and a clause that
    completes "which checks this:", in lowercase and with no final
    period. caisson calls `checks` with these arguments:

    - `outputs` is the evaluation result's outputs.
    - `system` is the evaluation result's system.
    - `pkgSets` is the package sets for that system, by package config
      name.
    - `pkgs` is the package set in `pkgSets` that the configuration
      selects.
    - `name` is the configuration name.
    - `root` is the `root` given to `mkLib`, null where the
      composition has none.

    For a top configuration, `name` is the `name` given to `mkLib`, null
    where `mkLib` is given none. The check names that `checks` returns
    are computed from `system`, `name`, and `root`, or from names that the
    configuration modules declare, such as flake packages. A
    configuration whose package set fails, or whose ecosystem source
    caisson refuses, then fails its check derivations. The `checks`
    output lists those checks beside the checks from the other
    configurations. A configuration annotates a default check, or
    turns it off, with the entry of the same name in
    `caisson.checks`.

    A configuration declares the `evaluation` check for each system
    where none of its other checks is enabled, so that one of its
    checks fails where it misspells an option, fails an assertion, or
    is refused. A configuration with no system declares it for each
    system in force where it is declared.

    A top configuration's default checks are the `registries` check, the
    checks over the root (see
    [`rootChecksOf`](lib-caisson-integrations.md#lib.caisson.integrations.rootChecksOf)),
    and the default checks that its integration's `checks` returns. A
    name that two of these sources give is refused where the check
    names are evaluated. The message names the check, both sources, and the
    positions that declare each. It says to rename one of them.

    The record writes two code positions for a default check: the
    position where the integration passes `checks`, and the position
    of the definition in the parent that declares the configuration.
    A top configuration has no parent configuration, so the record writes
    the first position alone for its default checks. The manifest
    records the configuration's checks in `checks`, by system and then
    name, each with its `derivation`, `category`, `description`, `enable`, `refusal`,
    `code`, and `top`. `top` is null, except for a check of a test top
    configuration that a declaration with a `top` declares, where it
    holds the declaration's `name`, the `check` in the test top
    configuration, and that check's `record`.

    ## Publication

    `exportsTo` says how the configuration is published, and the
    builder records it on the manifest, with `exportsToPosition`, the
    file and line number where the integration wrote it. `value` takes
    the configuration manifest and returns what a top configuration
    publishes for it in the `configurations` output, as
    `configurations.<integration>.<name>`.

    `only` takes the manifest and says whether the configuration is
    published at all. A configuration that it leaves out is exported
    to the parent all the same. The NixOps4 composite integration uses
    `only` to leave out a composite nested in another composite, which
    is a member of that composite.

    `upstream` is the integration's upstream mapping. It names the
    compatibility output, which is the output where the ecosystem's
    tools look for the integration's configurations. A top configuration
    derives that output from `configurations.<integration>`. The
    mapping is the only place an integration names its compatibility
    output. `attrset` is the output attribute set. The NixOS
    integration maps its configurations to `nixosConfigurations`. Each
    value in the compatibility output is the value in `configurations`
    that it is derived from. An integration whose ecosystem's tools
    look for no output gives no mapping, and its configurations are published in
    `configurations` alone.

    `single` says that the compatibility output is a single value,
    not values by name, as `colmenaHive` is. The output's value is
    the value of the only configuration published there, whatever name
    it is declared under. A second configuration for that output is
    refused. The refusal gives the paths of both and names
    `caisson.exported.<integration>`, which chooses the configuration
    to export.

    `rootChecks`, in a mapping with `single`, gives checks over the
    top configuration's root (`mkLib`'s `root`). Its arguments are the
    manifest of the configuration that the output takes, that
    configuration's value, the root, and the system. It returns checks
    by name, each a check as `checks` returns them. A top configuration that
    has a root declares these checks beside `registries`. A top
    configuration with no root, or with no configuration for the output, has
    none of them. Where the output refuses its configurations, each of
    these checks fails with that refusal. The check names are computed
    without evaluating the configuration. The treefmt-nix integration
    gives the `treefmt` check this way.

    `bySystem` says that the compatibility output is keyed by system
    first, as flakes key `packages` and `formatter`. Each
    configuration is published under the system it is evaluated for,
    as `<attrset>.<system>.<name>`. The name follows the usual rules
    over its path, without the systems on the path. When caisson
    refuses two configurations that would share a name, it prints each
    path with its systems. With `single` too, the output has a single
    configuration for each system, as `formatter.<system>` is the
    treefmt-nix configuration's wrapper for that system. When caisson
    refuses a second configuration for a system, it prints the paths
    with their systems as well. A configuration with no system, that
    is, not evaluated per system, is refused in such an output. The
    mapping changes the compatibility output alone. In
    `configurations`, each evaluation result has a name, with its
    system in the name where results of several systems would
    otherwise share it.

    `name` is for an integration whose configurations are published
    under a name other than their attribute name. It takes the
    attribute name that the configuration is exported under, and its
    manifest. It returns `value`, the name to publish the
    configuration under. It can also return `description`, a sentence
    that says how the name was formed. The home-manager integration
    uses it to name a home-manager configuration nested in a NixOS
    configuration: the home-manager configuration name, `@`, and the
    NixOS configuration name, as in `alice@laptop`.

    A structural or flake-parts configuration is built with no
    `exportsTo` and is not published under a name. Its child
    configurations are published, with its attribute name as a segment
    of their paths.

    A deferred configuration entry is published in the same way, from
    the `exportsTo` in its `record`
    ([Deferred configurations](lib.md#deferred-configurations)).
    `value` and `only` then receive the entry, which contains the name,
    the type, the class, and the parent. No configuration nested in
    the entry is evaluated when the flake is evaluated, so the entry
    exports nothing else to its parent.

    # Inputs

    Takes an attribute set with these attributes:

    `type` (String; _required_)

    : The name of the integration, as `lib.caisson.mkConfiguration`
      takes it.

    `perSystem` (Bool; default `false`)

    : Whether the configuration is evaluated per system.

    `system` (Null | String; default `null`)

    : The system that a configuration not evaluated per system is
      evaluated for, null for none. The manifest records it as
      `system`, and the per-system configurations nested in the
      configuration are evaluated for it.

    `structural` (Bool; default `false`)

    : Whether the configuration groups the configurations nested in
      it. The configurations declared in it receive what the
      configuration above it gives its direct children
      (`caisson.forDirectChildren`). The structural integration passes
      `true`.

    `defaultPkgs` (Null | (AttrSet -> Pkgs); default `null`)

    : The package set selection that the configuration was
      constructed with. The builder records it on the manifest (see
      [`pkgSetOf`](lib-caisson-integrations.md#lib.caisson.integrations.pkgSetOf)).
      The configuration runs on the selected set, and so do the
      configurations nested in it unless they or a configuration
      between them select another.

    `exportsTo` (Null | ExportsTo; default `null`)

    : How the configuration is published, as "Publication" above
      describes. Null for a configuration that is not published under
      a name.

    `activation` (Null | AttrSet; default `null`)

    : Given by an integration whose configurations are activated on a
      computer or for a user: NixOS, nix-darwin, system-manager,
      home-manager, and hjem configurations. The manifest records it.
      Each attribute other than `standsAlone`, a Bool, is a function
      of a manifest of the configuration:

      - `identity` returns the store path that identifies what the
        activation applies, computed from the childless evaluation's
        result, or null where there is none.
      - `standsAlone`, when true, says that the configuration is
        applied by itself, as a NixOS configuration is activated on
        the computer it describes, so it checks no configuration above
        it.
      - `marker` returns the path of the file that the activation
        writes that identity into, as shell text, which may use
        variables such as `$HOME`. A configuration with an activation
        that is nested in another configuration with an activation
        checks the marker of the nearest such configuration above it
        when it is activated (see
        [`driftCheckOf`](lib-caisson-integrations.md#lib.caisson.integrations.driftCheckOf)).
      - `profileAdapter`, where an integration gives it, takes a full
        manifest of the configuration and returns the configuration's
        Nix profiles as data: `activate`, the program that
        activates it, and `profiles`, by name, each with its `path`,
        the store path it `holds` once the configuration is applied,
        and `setBy`, what sets it. The home-manager integration gives
        one.

    `selection` (Null | AttrSet; default `null`)

    : `{ class; args; }`: the configuration class, and the arguments
      that the configuration was constructed with. From it, the
      builder records how the configuration selected its modules, as
      `moduleImports`, and the arguments that it handed to the
      evaluator, as `evaluatorArgs`. Each caisson integration passes
      it. It may contain `integration`, the integration whose registered
      configurations the configuration takes its file from by its name
      (see
      [`configModuleOf`](lib-caisson-integrations.md#lib.caisson.integrations.configModuleOf)),
      for an integration that makes configurations of another's type:
      nixos-minimal makes configurations of the type `nixos` from
      `configs/nixos-minimal`. It defaults to `type`. The manifest
      records it as `configGroup` where the configuration is given no
      `configModule`, and null where it is given one. Null for a
      configuration whose modules are not selected from a class.

    `checks` (AttrSet -> AttrsOf Check; default `_: { }`)

    : The default checks, as "Checks" above describes.

    `checkCategories` (AttrsOf AttrSet; default `{ }`)

    : The categories of checks that the integration declares, by name,
      each `{ description; volatile ? false; }`, for the categories its
      default checks name beyond those caisson declares
      (`caisson.checkCategories`).

    `dependencies` (Null | AttrSet; default `null`)

    : Pinned dependencies that the configuration adds to its parent
      configuration's dependencies, in the shape a pin reader returns them.
      The flake-parts integration passes the `dependencies` argument
      of its `mkConfiguration`, null by default. The other
      integrations leave the argument out. The manifest of a
      configuration given dependencies that are not null records
      `dependencies` and `shadowedDependencies`. The argument is forced
      when those fields are forced, so a configuration whose manifest
      nothing forces reads no pin file.

    `evaluate` ({ lib :: Lib; manifest :: Manifest; crossChildFull? :: Null | Manifest; } -> AttrSet; _required_)

    : The integration step that calls its evaluator, as "What
      `evaluate` returns" above describes.

    # Type

    ```
    mkModuleConfiguration ::
      {
        type :: String;
        perSystem? :: Bool;
        system? :: Null | String;
        structural? :: Bool;
        defaultPkgs? :: Null | (AttrSet -> Pkgs);
        exportsTo? :: Null | ExportsTo;
        activation? :: Null | AttrSet;
        selection? :: Null | {
          class :: String;
          args :: AttrSet;
          integration? :: String;
        };
        checks? :: {
          outputs :: AttrSet;
          system :: String;
          pkgs :: Pkgs;
          pkgSets :: AttrsOf Pkgs;
          name :: Null | String;
          root :: Null | AttrSet;
        } -> AttrsOf Check;
        checkCategories? :: AttrsOf {
          description :: String;
          volatile? :: Bool;
        };
        dependencies? :: Null | AttrSet;
        evaluate ::
          {
            lib :: Lib;
            manifest :: Manifest;
            crossChildFull? :: Null | Manifest;
          }
          -> Evaluated;
      }
      -> Configuration

    Check :: {
      derivation :: Derivation;
      category :: String;
      description :: String;
    }

    Evaluated :: {
      value :: a;
      outputs? :: AttrSet;
      config? :: AttrSet;
      options? :: AttrSet;
      confirm? :: b -> b;
      modules? :: [Module | Unit];
      children? :: AttrsOf (AttrsOf Manifest);
      argsNeeded? :: AttrSet;
      discoverArgs? :: { system :: String; } -> Null | Derivation;
      ecosystems? :: AttrsOf AttrSet;
      checkDeclarations? :: AttrsOf AttrSet;
      graph? :: Null | [AttrSet];
      events? :: [AttrSet];
    }

    ExportsTo :: {
      value :: Manifest -> a;
      upstream? :: Null | {
        attrset :: String;
        single? :: Bool;
        bySystem? :: Bool;
        rootChecks? :: {
          manifest :: Manifest;
          value :: a;
          root :: AttrSet;
          system :: String;
        } -> AttrsOf Check;
      };
      only? :: Manifest -> Bool;
      name? :: { name :: String; manifest :: Manifest; } -> {
        value :: String;
        description? :: String;
      };
    }
    ```
  */
  mkModuleConfiguration =
    args@{
      type,
      perSystem ? false,
      system ? null,
      structural ? false,
      defaultPkgs ? null,
      exportsTo ? null,
      activation ? null,
      selection ? null,
      checks ? _: { },
      checkCategories ? { },
      dependencies ? null,
      evaluate,
    }:
    let
      # Where the integration writes its default checks and its
      # categories, for the `code` of each in the record.
      codeOfArgument =
        name:
        let
          position = positionOf (builtins.unsafeGetAttrPos name args);
        in
        if position == null then [ ] else [ position ];
      defaultChecksCode = codeOfArgument "checks";
      declaredCategories = builtins.mapAttrs (_: category: {
        inherit (category) description;
        volatile = category.volatile or false;
        code = codeOfArgument "checkCategories";
      }) checkCategories;
    in
    final.caisson-core.mkConfiguration {
      inherit
        type
        perSystem
        system
        structural
        ;
      # The class of the configuration, where the additions for the
      # nearest children of that class connect.
      class = if selection == null then null else selection.class;
      recordFromEvaluation = [
        "checkCategories"
        "checks"
        "checkStages"
        "childDeclarations"
        "childrenCode"
        "declaration"
        "ecosystems"
        "namespaces"
        "pkgSet"
        "refusal"
        "registryEntries"
      ]
      ++ (if selection == null then [ ] else [ "moduleImports" ])
      ++ (
        if dependencies != null then
          [
            "dependencies"
            "shadowedDependencies"
          ]
        else
          [ ]
      );
      record =
        (if defaultPkgs == null then { } else { inherit defaultPkgs; })
        // (
          if exportsTo == null then
            { }
          else
            {
              inherit exportsTo;
              exportsToPosition = positionOf (builtins.unsafeGetAttrPos "exportsTo" args);
            }
        )
        // (if activation == null then { } else { inherit activation; })
        # Which arguments the configuration handed to the evaluator
        # as it gave them, and where.
        // (
          if selection == null then
            { }
          else
            {
              evaluatorArgs = evaluatorArgsAccountOf selection.args;
              configGroup =
                if (selection.args.configModule or null) == null then selection.integration or type else null;
            }
        );
      # caisson-core hands `crossChildFull` to an `evaluate` that
      # names it, so this one names it and passes it on to the
      # integration's `evaluate` where that names it too.
      evaluate =
        {
          lib,
          manifest,
          crossChildFull ? null,
        }@given:
        let
          # What the integration evaluates. A source the
          # configuration uses that caisson refuses
          # (`ecosystemSrcRefusalOf`), carried as the `refusal` of
          # the account of that source, refuses the configuration
          # whole: it is taken from `standIn`, an evaluation of the
          # options of caisson alone, so it has no child
          # configurations and no exports, and its value, its
          # outputs and its checks fail with the refusal. The
          # configurations beside it and above it evaluate. An
          # evaluator taken from the source cannot evaluate the
          # options of caisson at all, and the modules of the child
          # configurations of another may come from the source,
          # so the configuration is the unit the refusal confines.
          # The stand-in declares `caisson.checks`, which the checks
          # of every configuration are taken from. Where the
          # integration returns `checkDeclarations`, the stand-in
          # returns `checkDeclarations` too, taken from its
          # `caisson.checks`, for each system that the integration's
          # `checkDeclarations` names. So the integration's default
          # checks are published under their names and fail with the
          # refusal.
          ofIntegration = evaluate (
            if builtins.functionArgs evaluate ? crossChildFull then
              given
            else
              builtins.removeAttrs given [ "crossChildFull" ]
          );
          evaluatedEcosystems = ofIntegration.ecosystems or { };
          refusals = builtins.concatMap (
            account:
            let
              # The refusal of a source that is missing or that the
              # check refuses. A refusal that throws counts as none,
              # and the error surfaces where the source is used.
              read = builtins.tryEval (account.refusal or null);
            in
            if read.success && read.value != null then [ read.value ] else [ ]
          ) (builtins.attrValues evaluatedEcosystems);
          refused = refusals != [ ];
          refusal = builtins.head refusals;
          standIn =
            let
              evaluation = given.lib.evalModules {
                class = if selection == null then null else selection.class;
                specialArgs.lib = given.lib;
                modules = [
                  closure-lib.caisson.modules.generic.caisson
                  closure-lib.caisson.modules.generic.top-level-checks
                  uncheckedModule
                ];
              };
            in
            {
              value = throw refusal;
              inherit (evaluation) config options;
              graph = null;
              outputs =
                let
                  names = builtins.tryEval (builtins.attrNames (ofIntegration.outputs or { }));
                in
                final.genAttrs (if names.success then names.value else [ ]) (_: null);
              ecosystems = evaluatedEcosystems;
            }
            // (
              if ofIntegration ? checkDeclarations then
                {
                  checkDeclarations =
                    let
                      systems = builtins.tryEval (builtins.attrNames ofIntegration.checkDeclarations);
                      declared = checkDeclarationsOf {
                        option = evaluation.options.caisson.checks;
                        value = evaluation.config.caisson.checks;
                      };
                    in
                    final.genAttrs (if systems.success then systems.value else [ ]) (_: declared);
                }
              else
                { }
            );
          evaluated = if refused then standIn else ofIntegration;
          # Forcing `config` forces the refusal of an evaluation that
          # returns no options under `caisson` first.
          config = builtins.seq caissonOptions (evaluated.config or evaluated.value.config);
          options =
            evaluated.options
              or (if builtins.isAttrs evaluated.value then evaluated.value.options or { } else { });
          # The options under `caisson`, which every configuration
          # declares through the framework module of its class. An
          # integration whose evaluator keeps the options to itself
          # returns them as `options`, and one that returns none of
          # them is refused: caisson takes the checks, categories,
          # stages, children, and additions of the configuration
          # from them.
          caissonOptions =
            options.caisson or (throw ''
              caisson: ${what} has no options under `caisson`, so caisson has no options to
              take the checks, check categories, check stages, child configurations, and
              additions for the child configurations from. The framework module of the
              class declares them. An `ecosystemArgs` that replaces the module list of
              the ${type} evaluator, such as `modules`, or `configuration` for
              home-manager, leaves that module out unless the list holds it. An
              integration whose `evaluate` keeps the options to itself returns them as
              `options`, with `caisson` among them.
            '');
          # The options as the readers of the options under
          # `caisson` take them.
          withCaissonOptions = {
            caisson = caissonOptions;
          };

          outputs =
            (
              if refused then
                builtins.mapAttrs (_: _: throw refusal) (evaluated.outputs or { })
              else
                evaluated.outputs or { }
            )
            // {
              exports = config.caisson.exports;
              checks = checksOf given.manifest;
            };

          what = configurationTextOf given.manifest;

          # The configuration that declares this configuration: the
          # parent, or, for an evaluation result of a configuration
          # evaluated per system, the parent of its system. Null for
          # a top configuration, whose parent is the manifest of the lib.
          declaring =
            let
              parent = given.manifest.parent or null;
              above = if (parent.type or null) == "system" then parent.parent or null else parent;
            in
            if above == null || (above.type or "lib") == "lib" then null else above;

          # The positions of the definitions in the parent
          # configuration that declare this configuration, as the
          # parent records them in `childrenCode`.
          declaringCode =
            let
              recorded = if declaring == null then null else declaring.childrenCode or null;
            in
            if recorded == null || !(given.manifest ? name) then
              [ ]
            else
              (recorded.${type} or { }).${toString given.manifest.name} or [ ];

          # The check `evaluation` of the configuration for a
          # system, by name, which a configuration declares for a
          # system where no other check of it for that system is
          # enabled, so that one of its checks fails where its
          # evaluation does (`confirm`). Its category is `eval`, and
          # its derivation builds nothing. The derivation runs
          # `/bin/sh`, so it needs no package set.
          evaluationCheckFor =
            system:
            let
              declared = {
                evaluation = {
                  derivation = builtins.derivation {
                    name = "evaluation";
                    inherit system;
                    builder = "/bin/sh";
                    args = [
                      "-c"
                      "echo pass > $out"
                    ];
                  };
                  category = "eval";
                  description = "the configuration defines no option that does not exist, its assertions hold, and caisson refuses none of its arguments";
                  # The position of the attribute `evaluation` in
                  # this file, and the position of the definition
                  # that declares the configuration.
                  code =
                    (
                      let
                        position = positionOf (builtins.unsafeGetAttrPos "evaluation" declared);
                      in
                      if position == null then [ ] else [ position ]
                    )
                    ++ declaringCode;
                };
              };
            in
            declared;

          # The checks of the configuration for a system, from the
          # declarations of its modules: the default checks of the
          # integration for that system, the check `registries` at a
          # top configuration, the checks the modules declare, and, where
          # none of those is enabled, the check `evaluation`. caisson
          # calls `checks` with the outputs, the system, the package
          # sets for that system, by the name of the package config,
          # as `pkgSets`, the set the selection of the configuration
          # picks of them as `pkgs`, the name of the configuration as
          # `name`, and the root of the top configuration as `root`.
          checksFor =
            system:
            let
              messages = {
                context = "caisson.checks";
                what = "the checks of ${what} for ${system}";
              };
              pkgSets = pkgSetsForSystem messages given.manifest system;
              pkgs = pkgSetOf messages given.manifest pkgSets;
              ofIntegration =
                builtins.mapAttrs
                  (
                    _: check:
                    check
                    // {
                      code = defaultChecksCode ++ declaringCode;
                    }
                  )
                  (checks {
                    inherit
                      outputs
                      system
                      pkgs
                      pkgSets
                      ;
                    name = given.manifest.name or null;
                    root = given.manifest.root or null;
                  });
            in
            listChecks system (
              defaultsFor system (
                ofTopFor system
                ++ [
                  {
                    source = "a default check of the ${type} integration";
                    checks = ofIntegration;
                  }
                ]
              )
            );

          # The check `registries` and the checks over the root
          # (`rootChecksOf`) for a system of a top configuration, each as
          # `{ source; checks; }`, and nothing in a configuration nested
          # in it.
          ofTopFor =
            system:
            if declaring == null then
              [
                {
                  source = "the check that every top configuration carries";
                  checks = registriesCheckOf {
                    inherit system;
                    inherit (given) manifest;
                  };
                }
                {
                  source = "a check over the root of the top configuration (`rootChecksOf`)";
                  checks = rootChecksOf {
                    entries = outputs.exports.configurations or [ ];
                    inherit system;
                    root = given.manifest.root or null;
                  };
                }
              ]
            else
              [ ];

          # The default checks of the configuration for a system, by
          # name, from `sources`, each `{ source; checks; }`, where
          # `source` says where its checks come from in the messages.
          # A name that two sources give is refused where the names
          # are evaluated, with the check and both sources.
          defaultsFor =
            system: sources:
            (builtins.foldl'
              (
                merged:
                { source, checks }:
                let
                  shared = builtins.filter (name: merged.checks ? ${name}) (builtins.attrNames checks);
                  name = builtins.head shared;
                  earlier = merged.from.${name};
                in
                if shared != [ ] then
                  throw ''
                    caisson: the check `${name}` of ${what} for ${system} is declared
                    twice: as ${earlier}, declared at ${showCode merged.checks.${name}.code},
                    and as ${source}, declared at ${showCode checks.${name}.code}. Rename
                    one of them.
                  ''
                else
                  {
                    checks = merged.checks // checks;
                    from = merged.from // builtins.mapAttrs (_: _: source) checks;
                  }
              )
              {
                checks = { };
                from = { };
              }
              sources
            ).checks;

          # The checks of the configuration for a system, from the
          # default checks `defaults` and the declarations of its
          # modules, with the check `evaluation` where none of those
          # is enabled.
          listChecks =
            system: defaults: declarations:
            let
              listedWith =
                defaults:
                checksOfConfiguration {
                  inherit
                    what
                    type
                    system
                    defaults
                    ;
                } declarations;
              withoutEvaluation = listedWith defaults;
              # The checks of the configuration, with the check
              # `evaluation` (`evaluationCheckFor`) where no other
              # check of the configuration for the system is
              # enabled, whether the integration or the modules
              # declare it. Whether one is enabled comes from the
              # names and the `enable` of the checks.
              listed =
                if
                  builtins.any (name: withoutEvaluation.${name}.enable) (
                    builtins.attrNames (builtins.removeAttrs withoutEvaluation [ "evaluation" ])
                  )
                then
                  withoutEvaluation
                else
                  listedWith (defaults // evaluationCheckFor system);
              # `value`, after the `refusal` of each check with
              # `enable = false` is forced, so the refusal of an entry
              # that is turned off fails every check of the
              # configuration.
              offConfirm =
                value:
                builtins.foldl' (
                  returned: check: if check.enable then returned else builtins.seq check.refusal returned
                ) value (builtins.attrValues listed);
            in
            builtins.mapAttrs (
              _: check: check // { derivation = confirmChecks (offConfirm check.derivation); }
            ) listed;

          # Returns its argument where the configuration passes its
          # check and its assertions (`confirm` of `evaluate`). An
          # integration whose `value` is a module evaluation it
          # runs with the check on may return no `confirm`: the
          # check of that evaluation and its assertions decide.
          confirm =
            if refused then
              _: throw refusal
            else if evaluated ? confirm then
              evaluated.confirm
            else if (evaluated.value._type or null) == "configuration" then
              value: builtins.seq evaluated.value._module (assertionsConfirm evaluated.value value)
            else
              throw ''
                caisson: the ${type} integration returns no `confirm` from its `evaluate`, and
                its `value` is not a module evaluation, so the checks of ${what}
                cannot fail where the configuration fails. Return `confirm` of
                `lib.caisson.integrations.deferOptionCheck`.
              '';

          # `confirm`, after every field of the declarations of checks
          # is forced (`declarationsConfirm`) and the errors of the
          # categories (`categoriesHere`) that are `unreadable` are
          # raised. The derivation of every check of the
          # configuration passes through it, so an entry of
          # `caisson.checks` or of `caisson.checkCategories` that the
          # module system refuses, or a field of an entry of
          # `caisson.checks` that fails when it is forced, fails every
          # check of the configuration, as a definition of an option
          # that does not exist does.
          confirmChecks =
            value:
            confirm (
              builtins.foldl' (returned: declarations: declarationsConfirm declarations returned)
                (
                  if declaring == null then
                    value
                  else
                    builtins.foldl' (
                      returned: category:
                      if category.unreadable or false then builtins.seq category.description returned else returned
                    ) value (builtins.attrValues categoriesHere)
                )
                (
                  if evaluated ? checkDeclarations then
                    builtins.attrValues evaluated.checkDeclarations
                  else
                    [ declaredHere ]
                )
            );

          # The system of this evaluation result: the system it is
          # evaluated for, or, for a configuration nested in an
          # evaluation result that has a system, the system of the
          # nearest such evaluation result above it. A disko
          # configuration nested in a NixOS configuration
          # evaluated for aarch64-linux has the system aarch64-linux.
          # Null where neither has a system.
          system =
            let
              above = builtins.filter (ancestor: ancestor ? system) (given.manifest.ancestors or [ ]);
            in
            if given.manifest ? system then
              given.manifest.system
            else if above == [ ] then
              null
            else
              (last above).system;

          declaredHere = checkDeclarationsOf {
            option = caissonOptions.checks;
            value = config.caisson.checks;
          };

          # The checks of a system on which the configuration
          # declares no check: the check `registries` in a top
          # configuration, and the check `evaluation` elsewhere.
          undeclaredChecksFor = system: listChecks system (defaultsFor system (ofTopFor system)) { };

          # The declarations of `caisson.checks` of an evaluation
          # result that has no system. An entry with a `derivation`
          # or a `top` is listed under its name, with no `top`, and
          # is refused where its `derivation`, its `category`, or its
          # `refusal` is forced. An entry with neither annotates a
          # check, as it does in a configuration that has a system.
          withoutSystemDeclarations = builtins.mapAttrs (
            name: declaration:
            let
              message = ''
                caisson: `caisson.checks.${name}` of ${what}, defined at ${showCode declaration.code},
                declares a check, and the evaluation result of the configuration has no
                system: it is not evaluated for a system, and no configuration above it
                is. Declare the check in a configuration evaluated for a system, such as
                a NixOS configuration, or under `perSystem` of a structural or flake-parts
                configuration. An entry with neither a `derivation` nor a `top` annotates
                the check `evaluation` of the configuration.
              '';
            in
            declaration
            // {
              top = null;
              derivation =
                if (declaration.top or null) != null || declaration.derivation != null then throw message else null;
            }
          ) declaredHere;

          # The systems in force where the configuration is
          # declared, none where the manifest records them as null.
          declaredSystems =
            let
              systems = given.manifest.systems or null;
            in
            if systems == null then [ ] else systems;

          # The flake-parts and structural integrations return the
          # declarations of each system as `checkDeclarations`, taken
          # from `perSystem` for each system of the children of the
          # configuration. Such a configuration declares the check
          # `evaluation` for each system in force where it is
          # declared that is not among them, where `perSystem`
          # declares nothing. In any other configuration the modules
          # declare the checks in `caisson.checks`, for the system of
          # the evaluation result. An evaluation result that has no
          # system declares the check `evaluation` for each system in
          # force where the configuration is declared, and its
          # `caisson.checks` annotate that check on each of those
          # systems (`withoutSystemDeclarations`).
          recordedChecks =
            if evaluated ? checkDeclarations then
              builtins.mapAttrs checksFor evaluated.checkDeclarations
              // genAttrs (builtins.filter (
                system: !(evaluated.checkDeclarations ? ${system})
              ) declaredSystems) undeclaredChecksFor
            else if system != null then
              { ${system} = checksFor system declaredHere; }
            else
              genAttrs declaredSystems (
                system: listChecks system (defaultsFor system (ofTopFor system)) withoutSystemDeclarations
              );

          # The positions of the definitions that declare the child
          # configurations of this configuration, by integration
          # and then name (`childrenCodeOf`).
          recordedChildrenCode = childrenCodeOf withCaissonOptions;

          # The registry entries this evaluation result evaluated,
          # with the `caisson` options they define
          # (`registryEntriesOf`). An evaluator that returns no import
          # graph of its modules gives no record of them.
          recordedRegistryEntries =
            let
              graph =
                evaluated.graph
                  or (if builtins.isAttrs evaluated.value then evaluated.value.graph or null else null);
            in
            if graph == null then
              { }
            else
              registryEntriesOf {
                inherit graph;
                options = withCaissonOptions;
                inherit (given) lib;
              };

          # The categories the modules declare, by name. In a
          # configuration nested in the top configuration, an entry whose
          # `description` or `volatile` the module system refuses
          # to evaluate, such as an entry that defines a field that does
          # not exist, has `unreadable` set, and its `description`
          # and `volatile` fail with that error (`categoriesUnion`).
          # In a top configuration, such an entry fails each check of its
          # category.
          categoriesHere = builtins.mapAttrs (
            name: category:
            let
              code = definitionCodeOf caissonOptions.checkCategories name;
              listed = builtins.seq category.description (builtins.seq category.volatile null);
            in
            if declaring == null || (builtins.tryEval listed).success then
              {
                inherit (category) description volatile;
                inherit code;
              }
            else
              {
                description = listed;
                volatile = listed;
                unreadable = true;
                inherit code;
              }
          ) config.caisson.checkCategories;

          # The categories that the test top configurations of the enabled
          # entries of `caisson.checks` with a `top` declare, each
          # set of them as its `caisson.manifest.checkCategories`
          # records it. A test top configuration whose manifest records no
          # categories, or whose manifest throws when it is forced,
          # declares none here.
          categoriesOfTops =
            let
              declarationSets =
                if evaluated ? checkDeclarations then
                  builtins.attrValues evaluated.checkDeclarations
                else
                  [ declaredHere ];
              ofTop =
                top:
                let
                  categories =
                    let
                      manifest = (top.caisson or { }).manifest or null;
                    in
                    if builtins.isAttrs manifest then manifest.checkCategories or null else null;
                  read = builtins.tryEval (builtins.isAttrs categories);
                in
                if read.success && read.value then
                  builtins.mapAttrs (_: category: {
                    inherit (category) description volatile;
                    code = category.code or [ ];
                  }) categories
                else
                  { };
            in
            builtins.concatMap (
              declarations:
              builtins.map (declaration: ofTop declaration.top) (
                builtins.filter (declaration: declaration.top != null && declaration.enable) (
                  builtins.attrValues declarations
                )
              )
            ) declarationSets;

          recordedCategories = categoriesUnion (
            [
              declaredCategories
              categoriesHere
            ]
            ++ categoriesOfTops
          );

          recordedStages = builtins.mapAttrs (name: stage: {
            inherit (stage) description select;
            code = definitionCodeOf caissonOptions.checkStages name;
          }) config.caisson.checkStages;
        in
        {
          value = if refused then throw refusal else evaluated.value;
          inherit outputs;
          children =
            evaluated.children or (given.lib.caisson.integrations.childrenOf {
              options = withCaissonOptions;
              inherit config;
            });
          # What the modules give the child configurations
          # (`caisson.forChildren`).
          forChildren = {
            extraDefaultModuleImports =
              additionsOf "extraDefaultModuleImports" caissonOptions.forChildren
                config.caisson.forChildren;
            excludedDefaultModuleImports =
              additionsOf "excludedDefaultModuleImports" caissonOptions.forChildren
                config.caisson.forChildren;
            extraDefaultTags =
              tagEntriesOf "extraDefaultTags" caissonOptions.forChildren
                config.caisson.forChildren;
            excludedDefaultTags =
              tagEntriesOf "excludedDefaultTags" caissonOptions.forChildren
                config.caisson.forChildren;
            defaultPkgs = config.caisson.forChildren.defaultPkgs;
            systems = config.caisson.forChildren.systems;
            inherit (config.caisson.forChildren) unsafeCrossChildReferences;
          };
          # What the modules give the nearest nested configurations
          # of a class (`caisson.forNearestChildren`).
          forNearestChildren = {
            extraDefaultModuleImports =
              additionsOf "extraDefaultModuleImports" caissonOptions.forNearestChildren
                config.caisson.forNearestChildren;
            excludedDefaultModuleImports =
              additionsOf "excludedDefaultModuleImports" caissonOptions.forNearestChildren
                config.caisson.forNearestChildren;
            extraDefaultTags =
              tagEntriesOf "extraDefaultTags" caissonOptions.forNearestChildren
                config.caisson.forNearestChildren;
            excludedDefaultTags =
              tagEntriesOf "excludedDefaultTags" caissonOptions.forNearestChildren
                config.caisson.forNearestChildren;
            inherit (config.caisson.forNearestChildren) unsafeCrossChildReferences;
          };
          # What the modules give the direct child configurations
          # of a class (`caisson.forDirectChildren`).
          forDirectChildren = {
            extraDefaultModuleImports =
              additionsOf "extraDefaultModuleImports" caissonOptions.forDirectChildren
                config.caisson.forDirectChildren;
            excludedDefaultModuleImports =
              additionsOf "excludedDefaultModuleImports" caissonOptions.forDirectChildren
                config.caisson.forDirectChildren;
            extraDefaultTags =
              tagEntriesOf "extraDefaultTags" caissonOptions.forDirectChildren
                config.caisson.forDirectChildren;
            excludedDefaultTags =
              tagEntriesOf "excludedDefaultTags" caissonOptions.forDirectChildren
                config.caisson.forDirectChildren;
            inherit (config.caisson.forDirectChildren) unsafeCrossChildReferences;
          };
          # What the evaluator received, as `declaration` events:
          # the integration's `evaluate` returns `modules`, the list
          # it handed the evaluator, with an `ecosystemUnit` where
          # the module list of the ecosystem is. An evaluator that
          # evaluates modules it was handed inside a module of the
          # configuration records those modules as `events` beside
          # them: the nixos-test integration records the modules of
          # each node of a test, which the test framework evaluates.
          events =
            declarationEventsOf {
              inherit (given) lib;
              modules = evaluated.modules or [ ];
            }
            ++ (evaluated.events or [ ]);
          record =
            let
              recorded = {
                # The checks of the configuration, by system and then
                # name, the categories of checks and the stages it
                # declares.
                checks = recordedChecks;
                checkCategories = recordedCategories;
                checkStages = recordedStages;
                # Where the child configurations are declared,
                # and the registry entries the evaluation result
                # evaluated.
                childrenCode = recordedChildrenCode;
                registryEntries = recordedRegistryEntries;
                # Where each part of the stack the configuration used came
                # from (`ecosystemAccountOf`): the library of the lib it
                # runs on, and each ecosystem the integration resolved,
                # which its `evaluate` returns as `ecosystems`.
                ecosystems = {
                  nixpkgs-lib = ecosystemAccountOf {
                    name = "nixpkgs-lib";
                    context = "the nixpkgs-lib entry";
                  } { manifest = given.lib.caisson-core.libManifest or { }; };
                }
                // builtins.mapAttrs (_: account: builtins.removeAttrs account [ "refusal" ]) evaluatedEcosystems;
                # The refusal of the configuration (`refusals`), null for
                # a configuration caisson does not refuse.
                refusal = if refused then refusal else null;
                # The names of the namespaces of the lib the configuration
                # runs on (`namespacesOf`).
                namespaces = namespacesOf given.lib;
                # The declarations of the child configurations.
                childDeclarations = childDeclarationsOf {
                  options = withCaissonOptions;
                  inherit (given) lib;
                };
              }
              # Which package config the configuration runs on and the
              # configuration that selected it (`pkgSetAccountOf`). A
              # configuration evaluated once for every system runs on
              # no single set, so it records the level alone.
              // {
                pkgSet =
                  pkgSetAccountOf
                    {
                      own = defaultPkgs != null;
                      inherit perSystem what;
                    }
                    given.manifest
                    (
                      pkgSetsForSystem {
                        context = "caisson.${type}";
                        inherit what;
                      } given.manifest given.manifest.system
                    );
              }
              # How the configuration selected its modules.
              // (
                if selection == null then
                  { }
                else
                  { moduleImports = selectionAccountOf selection { inherit lib manifest; }; }
              )
              # The dependencies the configuration and its child
              # configurations at any depth are evaluated with.
              // (
                if dependencies != null then
                  dependencyRecordOf {
                    inherit what dependencies;
                    inherit (given) manifest;
                  }
                else
                  { }
              );
            in
            recorded
            // {
              # The inputs of the evaluation. Reading them evaluates
              # none of the configuration's modules.
              declaration = {
                inherit (given.manifest) name;
                inherit type;
                system = given.manifest.system or null;
                args = if selection == null then { } else selection.args;
                tags =
                  if selection == null then
                    [ ]
                  else
                    tagsOf selection.class { inherit (given) manifest; } selection.args;
                moduleImports = recorded.moduleImports or null;
                inherit (recorded) ecosystems pkgSet;
              };
            };
        }
        # The args of a deferred configuration and the program that
        # finds them, where the integration's `evaluate` returns
        # them.
        // (if ofIntegration ? argsNeeded then { inherit (ofIntegration) argsNeeded; } else { })
        // (if ofIntegration ? discoverArgs then { inherit (ofIntegration) discoverArgs; } else { });
    };
}
