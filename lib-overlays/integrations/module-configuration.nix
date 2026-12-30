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
  # A configuration that is a module evaluation. `type` is the
  # name of the integration and `perSystem` whether it evaluates a
  # configuration per system, as caisson-core.mkConfiguration
  # takes them. `structural` is true for a configuration that groups
  # the configurations nested in it, as caisson-core.mkConfiguration
  # takes it: the configurations declared in it receive what the
  # configuration above it gives its direct children
  # (`caisson.forDirectChildren`). `evaluate` is the evaluator step of the
  # integration: it takes the lib and manifest the configuration is
  # evaluated with, `{ lib, manifest }`, and returns `value`, the
  # evaluation result as the evaluator returned it, `outputs`, the references into it that
  # the integration declares, `config` where the evaluated
  # options are not `value.config`, `options` where the options
  # are not `value.options`, and `confirm`, a function that
  # returns its argument where the configuration passes its check
  # of definitions of options that do not exist and its
  # assertions, and fails where it does not, as
  # `deferOptionCheck` returns it. An integration whose `value` is
  # the result of `evalModules`, read with the check on, may leave
  # `confirm` out, and the check and the assertions of `value`
  # decide. caisson then reads the options under `caisson` of its
  # configurations with the check on, so a refusal or a misspelled
  # option in any of them nested in a caisson top fails every
  # output of that caisson top. caisson passes the derivation of
  # every check of the configuration through `confirm`: the
  # default checks of the integration, the checks its modules
  # declare, and the checks of a test caisson top they declare.
  # A misspelled option, a failed assertion or a refused argument
  # (`refusalModule`) fails each of them where it is read, and the
  # names of the checks are read without the check. caisson reads
  # the options under `caisson` from the options of the
  # evaluation, and refuses a configuration whose `evaluate`
  # returns none of them. Its module
  # list carries `frameworkModules` of its class.
  #
  # The configurations its modules declare under
  # `caisson.children.<integration>`, of any integration,
  # are its children, and `caisson.exports`, which carries the
  # registry entries its selectors chose and the children it
  # exports, is its `exports` output. An integration whose
  # evaluator finalizes the children returns them as
  # `children`, by integration and then name, and they are its
  # children in place of those values. A deferred configuration
  # (`caisson-core.mkDeferredConfiguration`) finalizes its deferred
  # child configurations this way, with their part of its args.
  #
  # `evaluate` may also return `argsNeeded`, the args a deferred
  # configuration takes, and `discoverArgs`, the function of
  # `{ system }` that returns the program which finds them, or
  # null. The manifest carries both, as caisson-core describes
  # them. A configuration whose `evaluate` returns neither takes no
  # args.
  #
  # `defaultPkgs` is the selection of a package set the configuration
  # was constructed with, null when it was given none. It is
  # recorded on the manifest. The configuration runs on the selected
  # set, and so do the configurations nested in it unless they or a
  # configuration between them select another.
  #
  # `exportsTo` says how the configuration is published: `value`,
  # the function from the manifest of the configuration to what a
  # caisson top publishes in `configurations.<integration>.<name>`.
  # It may carry `name`, for an integration whose
  # configurations are known by a name other than the name they are
  # declared under: a function of `{ name, manifest }`, the name
  # the configuration is exported under and its manifest,
  # returning `value`, the name to publish it under, and
  # optionally `description`, a sentence saying what it did. It
  # may carry `only`, a function of the manifest that says whether
  # the configuration is published at all; a configuration it
  # leaves out is still exported to its parent. It may carry
  # `upstream`, the integration's upstream mapping: the
  # compatibility output a caisson top derives from
  # `configurations.<integration>` for the tools of the ecosystem,
  # as `attrset`, the output attribute set (`nixosConfigurations`),
  # with `single`, for an output that holds a single value
  # (`colmenaHive`), and `bySystem`, for an output keyed by the
  # system of each evaluation result first
  # (`packages.<system>.<name>`). A mapping with `single` may give
  # `rootChecks`, the checks over the root of a caisson top that the
  # configuration the output takes gives (`rootChecksOf`), as the
  # treefmt-nix integration gives the check `treefmt`. It is recorded on the manifest, with
  # `exportsToPosition`, the file and line number where the integration
  # wrote it, and applied where the configuration is exported
  # (`entriesOf`). Null for a configuration that is not published
  # under a name.
  #
  # `activation` is given by an integration whose configurations
  # are activated on a computer or for a user: NixOS, nix-darwin and
  # system-manager configurations, home-manager configurations, hjem
  # configurations. It holds
  # functions of a manifest of the configuration. `identity`
  # returns the store path that names what the activation applies,
  # computed from the result of the childless evaluation, or null
  # where there is none. `standsAlone`, when true, says the
  # configuration is applied by itself, as a NixOS configuration is
  # activated on the computer it describes, so that it checks no
  # configuration above it. `marker` returns the path of the file the activation
  # writes that identity into, as shell text, which may name
  # variables such as `$HOME`. It is recorded on the manifest. A
  # configuration with an activation that is nested in another
  # configuration with an activation checks the marker of the
  # nearest such configuration above it when it is activated (`driftCheckOf`). `profileAdapter`, where an
  # integration gives it, is a function of a full manifest of the
  # configuration that returns the Nix profiles of the
  # configuration as data: `activate`, the program that activates
  # it, and `profiles`, by name, each with its `path`, the store
  # path it `holds` once the configuration is applied, and `setBy`,
  # what sets it. The home-manager integration gives one. Null for
  # a configuration that is not activated.
  #
  # `selection` is `{ class; args; }`, the class of the configuration
  # and the arguments the configuration was constructed with, from
  # which the manifest records how the configuration selected its
  # modules as `moduleImports` (`selectionAccountOf`), and which
  # arguments it handed to the evaluator as it gave them as
  # `evaluatorArgs` (`evaluatorArgsAccountOf`). Null for a
  # configuration whose modules are not selected from a class. It
  # may carry `integration`, the integration whose registered
  # configurations the configuration takes its file from by its name
  # (`configModuleOf`), for an integration that makes configurations
  # of another's type: nixos-minimal makes configurations of the type
  # `nixos` from configs/nixos-minimal. It defaults to `type`. The
  # manifest records it as `configGroup` where the configuration is
  # given no `configModule`, and null where it is given one, so the
  # configurations nested in it know which registered file it took
  # by its name.
  #
  # What the modules give the child configurations is read from
  # `caisson.forChildren`, `caisson.forNearestChildren`, and
  # `caisson.forDirectChildren` (`additionsOf`, `tagEntriesOf`).
  #
  # The manifest records the inputs of the evaluation as
  # `declaration`: the name, the type, and the system of the
  # configuration, the arguments it was constructed with as `args`,
  # its tags (`tagsOf`), its module selection as `moduleImports`,
  # its `ecosystems`, and its `pkgSet`. Reading it evaluates none of
  # the modules of the configuration. The manifest records the
  # declarations of the child configurations as `childDeclarations`
  # (`childDeclarationsOf`), in the childless evaluation too.
  #
  # `checks` is a function that returns the default checks of the
  # integration for an evaluation result that has a system, by
  # name. caisson calls it with
  # `{ outputs, system, pkgs, pkgSets, name, root }`: `outputs` are
  # the outputs of the evaluation result as its manifest holds them,
  # `system` is the system of the evaluation result, `pkgSets` are
  # the package sets for that system by the name of the package
  # config, `pkgs` is the set the selection of the configuration
  # picks of them, `name` is the name of the configuration (at a
  # caisson top, the `name` of `mkLib`, null where `mkLib` is given
  # none), and `root` is the root of the caisson top
  # (`mkLib`'s `root`), null where it has none. The names of the
  # checks it returns are read from `system`, `name`, and `root`, or
  # from names the modules of the configuration declare, such as
  # the packages of a flake. A configuration whose package set or
  # ecosystem source fails then fails the derivations of its
  # checks, and the `checks` output that lists them evaluates.
  # Each check it returns is
  # `{ derivation; category; description; }`: `derivation` is the
  # derivation of the check for that system, `category` is the name
  # of a category of checks, and `description` is a clause that
  # completes "which checks this:" and says what the check checks.
  # The description begins in lowercase and has no final period.
  # The nixos integration declares the check `toplevel` with
  # `checks = { outputs, ... }: { toplevel = { derivation = outputs.toplevel; … }; }`.
  # A configuration annotates a default check, or turns it off,
  # with the entry of the same name in `caisson.checks`. An
  # evaluation result that has no system carries no default checks.
  #
  # An evaluation result that has no check enabled for a system
  # carries the check `evaluation` for that system
  # (`evaluationCheckFor`), so that one of its checks fails where
  # it misspells an option, fails an assertion, or is refused. An
  # evaluation result that has no system carries it for each
  # system in force where the configuration is declared. So does a
  # configuration that declares its checks under `perSystem`, for
  # each such system that its children are not evaluated for.
  #
  # The record writes two code positions for a default check: the
  # position where the integration passes `checks`, and the
  # position of the definition in the parent that declares the
  # configuration, the line of
  # `caisson.children.nixos.nas-1 = …` for the NixOS
  # configuration `nas-1`. A caisson top has no parent
  # configuration, so its default checks carry the first position
  # alone. Each configuration records in `childrenCode` the
  # positions of the definitions that declare its child
  # configurations, by integration and then name. A configuration
  # gets its position there, in the result of the childless
  # evaluation of its parent.
  #
  # A caisson top also carries the check `registries`
  # (`registriesCheckOf`), which reads `registryEntries`, the
  # record of the registry entries each evaluation result
  # evaluated (`registryEntriesOf`), and, where it has a root, the
  # checks over the root that the upstream mappings of its
  # single outputs give (`rootChecksOf`). A name that two of
  # `registries`, the checks over the root, and the default checks
  # of the integration of the caisson top give is refused, with the
  # check and both sources.
  # `checkCategories` are the categories of checks the integration
  # declares, by name, each `{ description; volatile ? false; }`,
  # for the categories its default checks name beyond those caisson
  # declares (`caisson.checkCategories`).
  #
  # The manifest records the checks of the configuration in
  # `checks`, by system and then name (`checksOfConfiguration`):
  # the default checks of the integration and the checks the modules
  # of the configuration declare, each with its `derivation`,
  # `category`, `description`, `enable`, `refusal` and `code`. It records the
  # categories of checks the integration and the modules declare in
  # `checkCategories`, and the stages the modules declare in
  # `checkStages`. The checks of the configuration and of the
  # configurations nested in it are gathered into `checks` of
  # its outputs (`checksOf`).
  #
  # `dependencies` are pinned dependencies the configuration adds to
  # the dependencies of its parent configuration, in
  # the shape a pin reader returns them. The flake-parts integration
  # passes them from the `dependencies` argument of its
  # `mkConfiguration`, and an integration that passes none leaves
  # the argument out. The manifest of a configuration given the
  # argument records `dependencies` and `shadowedDependencies`
  # (`dependencyRecordOf`). Whether the argument is given decides
  # the fields of the manifest, and its value is read when those
  # fields are read, so a configuration whose manifest nothing reads
  # reads no pin file.
  #
  # `system` is the system a configuration that is not evaluated
  # per system is evaluated for, null for none. caisson-core records
  # it as the `system` of the manifest, and the per-system
  # configurations nested in the configuration are evaluated for it.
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
        "registryEntries"
      ]
      ++ (if selection == null then [ ] else [ "moduleImports" ])
      ++ (
        if args ? dependencies then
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
          # configuration reads that caisson refuses
          # (`ecosystemSrcRefusalOf`), carried as the `refusal` of
          # the account of that source, refuses the configuration
          # whole: it is read from `standIn`, an evaluation of the
          # options of caisson alone, so it has no child
          # configurations and no exports, and its value, its
          # outputs and its checks fail with the refusal. The
          # configurations beside it and above it evaluate. An
          # evaluator read from the source cannot evaluate the
          # options of caisson at all, and the modules of the child
          # configurations of another may be read from the source,
          # so the configuration is the unit the refusal confines.
          # The stand-in declares `caisson.checks`, which the checks
          # of every configuration are read from. Where the
          # integration returns `checkDeclarations`, the stand-in
          # returns `checkDeclarations` too, read from its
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
              # A missing source throws where it is read, as it
              # does without the check.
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
          config = evaluated.config or evaluated.value.config;
          options =
            evaluated.options
              or (if builtins.isAttrs evaluated.value then evaluated.value.options or { } else { });
          # The options under `caisson`, which every configuration
          # declares through the framework module of its class. An
          # integration whose evaluator keeps the options to itself
          # returns them as `options`, and one that returns none of
          # them is refused: caisson reads the checks, categories,
          # stages, children and additions of the configuration
          # from them.
          caissonOptions =
            options.caisson or (throw ''
              caisson: the ${type} integration returns no options under `caisson` from its
              `evaluate`, so caisson cannot read ${what}: its checks, check
              categories, check stages, child configurations, and what it adds to
              them. Return the evaluated options as `options`, with `caisson` among them.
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

          what = "the ${type} configuration ${
            if given.manifest ? name then "`${toString given.manifest.name}`" else "at the caisson top"
          }";

          # The configuration that declares this configuration: the
          # parent, or, for an evaluation result of a configuration
          # evaluated per system, the parent of its system. Null for
          # a caisson top, whose parent is the manifest of the lib.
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
          # caisson top, the checks the modules declare, and, where
          # none of those is enabled, the check `evaluation`. caisson
          # calls `checks` with the outputs, the system, the package
          # sets for that system, by the name of the package config,
          # as `pkgSets`, the set the selection of the configuration
          # picks of them as `pkgs`, the name of the configuration as
          # `name`, and the root of the caisson top as `root`.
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
          # (`rootChecksOf`) for a system at a caisson top, each as
          # `{ source; checks; }`, and nothing in a configuration nested
          # in it.
          ofTopFor =
            system:
            if declaring == null then
              [
                {
                  source = "the check that every caisson top carries";
                  checks = registriesCheckOf {
                    inherit system;
                    inherit (given) manifest;
                  };
                }
                {
                  source = "a check over the root of the caisson top (`rootChecksOf`)";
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
          # are read, with the check and both sources.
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
              # declare it. Whether one is enabled is read from the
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
              # `enable = false` is read, so the refusal of an entry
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
          # reads with the check on may return no `confirm`: the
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
          # is read (`declarationsConfirm`) and the errors of the
          # categories (`categoriesHere`) that are `unreadable` are
          # raised. The derivation of every check of the
          # configuration passes through it, so an entry of
          # `caisson.checks` or of `caisson.checkCategories` that the
          # module system refuses, or a field of an entry of
          # `caisson.checks` that fails when it is read, fails every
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
          # declares no check: the check `registries` at a caisson
          # top, and the check `evaluation` elsewhere.
          undeclaredChecksFor = system: listChecks system (defaultsFor system (ofTopFor system)) { };

          # The declarations of `caisson.checks` of an evaluation
          # result that has no system. An entry with a `derivation`
          # or a `top` is listed under its name, with no `top`, and
          # is refused where its `derivation`, its `category`, or its
          # `refusal` is read. An entry with neither annotates a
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
          # declarations of each system as `checkDeclarations`, read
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
          # configuration nested in the caisson top, an entry whose
          # `description` or `volatile` the module system refuses
          # to read, such as an entry that defines a field that does
          # not exist, has `unreadable` set, and its `description`
          # and `volatile` fail with that error (`categoriesUnion`).
          # In a caisson top, such an entry fails each check of its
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

          # The categories that the test caisson tops of the enabled
          # entries of `caisson.checks` with a `top` declare, each
          # set of them as its `caisson.manifest.checkCategories`
          # records it. A test caisson top whose manifest records no
          # categories, or whose manifest throws when it is read,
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
                        context = "the pkgSet record";
                        what = "the configuration";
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
                if args ? dependencies then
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
              # none of the modules of the configuration.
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
