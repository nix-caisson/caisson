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
  # True when `manifest` is the manifest of a caisson top, or of an
  # evaluation result of a caisson top evaluated per system: a
  # configuration with no configuration above it.
  isCaissonTop =
    manifest:
    let
      parent = manifest.parent or null;
      above = if (parent.type or null) == "system" then parent.parent or null else parent;
    in
    above == null || (above.type or "lib") == "lib";

  # The module that turns off the check of definitions of options
  # that do not exist (`_module.check`) in the evaluation it is
  # added to.
  uncheckedModule = {
    _file = "caisson:deferOptionCheck";
    _module.check = final.mkOverride 0 false;
  };

  # `deferOptionCheck` for an evaluator whose module list needs the
  # package set of the configuration (`pkgSetPlaceholder`).
  # `unchecked` is the evaluation of the modules of `evaluation`
  # with their lists built over `pkgSetPlaceholder`
  # (`modulesOverPkgSetPlaceholder`, `moduleOverPkgSetPlaceholder`)
  # and `uncheckedModule` added. caisson reads `config`, `options`
  # and `graph` from it, so it finds the nested configurations,
  # the exports and the names of the checks without the package
  # set. `value` is `evaluation`, each attribute read after its
  # check passes, so a package set selection that fails fails each
  # value read from it. A caisson top gets `deferOptionCheck`, which
  # does not evaluate `unchecked`.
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

  # A module that refuses the configuration it is added to with
  # `message`, where the check of definitions of options that do
  # not exist runs (`deferOptionCheck`). It defines that check
  # (`_module.check`) as an error, at a priority above the default
  # and below `uncheckedModule`. The evaluation the configuration
  # publishes runs the check, so each value read from it fails with
  # `message`. The evaluation with the check off, which caisson
  # reads the child configurations, the exports and the checks
  # from, takes `false` from `uncheckedModule` and never reads the
  # error. An argument of a constructor that caisson refuses but
  # does not need to find the outputs of a flake is refused this
  # way, so the refusal fails the outputs of that configuration
  # alone. Every refusal module has the same key, so a
  # configuration refused twice reports one of the refusals.
  refusalModule = message: refusalModuleRaising (throw message);

  # `refusalModule` for an error that is raised when `error` is
  # evaluated, such as an entry of a registry that throws when it is
  # read.
  refusalModuleRaising = error: {
    key = "caisson.refusal";
    _file = "caisson:refusal";
    _module.check = final.mkOverride 50 error;
  };

  # True when `module` is a module `refusalModule` made.
  isRefusalModule = module: builtins.isAttrs module && (module.key or null) == "caisson.refusal";

  # The error of a module `refusalModule` made, raised.
  raiseRefusal = module: module._module.check.content;

  # `deferOptionCheck` for an integration whose upstream entry point
  # returns a result built from its module evaluation, but not the
  # evaluation, so the evaluation cannot be extended. `evaluate` is
  # a function from a list of modules to what the entry point
  # returns for the modules of the configuration with those
  # added. The result holds `checked`, what the entry point returns
  # with none added, which the integration publishes, and
  # `unchecked`, what it returns with `uncheckedModule` added,
  # which the integration reads the options of caisson from. Each
  # is evaluated when it is read. A caisson top gets `checked` as
  # both, as in `deferOptionCheck`. The entry point decides which
  # read of `checked` checks the definitions and the assertions,
  # so the integration returns `confirm` itself
  # (`mkModuleConfiguration`), from a read of `checked` that does.
  deferOptionCheckOf =
    manifest: evaluate:
    let
      checked = evaluate [ ];
    in
    {
      inherit checked;
      unchecked = if isCaissonTop manifest then checked else evaluate [ uncheckedModule ];
    };

  # A module evaluation that checks for definitions of options that
  # do not exist when its value or one of its checks is read, and
  # not when caisson reads the configurations it declares, its
  # exports or the names of its checks.
  # `evaluation` is what `evalModules` returns, or a result built on
  # it that keeps its `extendModules`, such as the result of NixOS'
  # eval-config.
  #
  # The module system checks the definitions of an evaluation on
  # every read of its `config` or `options`. caisson reads those of
  # every configuration to find the outputs of a flake, so without
  # this one misspelled option in one configuration fails every
  # output. Here the modules are evaluated once more with the check
  # off (`_module.check`), and that evaluation is read throughout:
  #
  # - `value` is `evaluation` with each attribute read from the
  #   evaluation with the check off, after the check of `evaluation`
  #   passes. `extendModules`, `type`, `class` and `_type` are those
  #   of `evaluation`, so an extension of `value` is checked. An
  #   attribute the extension does not carry, which a wrapper of
  #   `evalModules` may add to its result alone, is that of
  #   `evaluation`.
  # - `config`, `options` and `graph` are those of the evaluation
  #   with the check off, which `mkModuleConfiguration` reads. The
  #   import graph holds no option values, so `value` holds it
  #   without the check too.
  # - `confirm` is a function that returns its argument after the
  #   check of `evaluation` passes and every assertion of the
  #   evaluation holds (`assertionsConfirm`). `mkModuleConfiguration`
  #   passes the derivation of each check of the configuration
  #   through it, so a check fails where the configuration fails,
  #   while its name is read from the evaluation with the check
  #   off.
  #
  # The check of `evaluation` merges its option tree and reads no
  # option value. Nothing else of `evaluation` is evaluated.
  #
  # This keeps a misspelled option or a failed assertion confined
  # to its configuration. An error in the structure of the
  # configuration tree fails every output of the caisson top. The
  # output names of a caisson top include the outputs of the
  # configurations nested in it, and Nix needs every name of an
  # attribute set before it returns any of them. A missing import or
  # a missing file is such an error. A refused
  # `caisson.forChildren.systems` (`checkedChildSystems` in caisson-core)
  # is one, and so is a missing ecosystem source
  # (`resolveEcosystemSrc`). A constructor called with an argument
  # its pattern does not name is one: Nix refuses the call, so there
  # is no configuration to read the integration, the systems or the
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
  # a module argument, which caisson reads no option through. An
  # evaluator whose module list imports modules from the path of the
  # package set builds that list over a placeholder in the
  # evaluation with the check off (`deferOptionCheckBeside`). An
  # evaluator that evaluates the modules on the library of the
  # package set gets the library of the composition in a placeholder
  # set there (`pkgSetPlaceholderWithLib`).
  #
  # An ecosystem source that is not of its ecosystem, and an
  # `ecosystemSrc` that is not a function (`ecosystemSrcRefusalOf`),
  # fail the configuration that reads them and nothing beside it
  # (`mkModuleConfiguration`). So does the `ecosystemSrc` of a
  # home-manager configuration that names a home-manager other than
  # the declared one, which the account of its source carries as its
  # refusal. A caisson top with no name, with configurations
  # registered for its integration, is refused (`configModuleOf`),
  # and so fails every output, as every refusal of a caisson top does. A configuration
  # of one integration declared under another (`configurationTypeOf`)
  # is a structure error, and so is a colmena hive whose nodes cannot
  # be read, and a NixOps4 member that is both a resource and a
  # composite.
  #
  # `manifest` is the manifest of the configuration. A caisson top
  # has nothing beside it to keep from failing, since every output is
  # read from it, so the evaluation of a caisson top is returned as
  # it is and evaluated once.
  deferOptionCheck = manifest: deferOptionCheckFollowing manifest (_: [ ]);

  # `deferOptionCheck` for an evaluation that holds separate module
  # evaluations whose check of definitions of options
  # that do not exist follows the check of the evaluation
  # (`_module.check`), as `perSystem` of a flake-parts or a
  # structural configuration does. `following` is a function from
  # the `config` of an evaluation to the results of those module
  # evaluations, each a `config`. With the check off, they are
  # read without their check, so the names of the checks they
  # declare and the outputs they define are read where one of them
  # defines an option that does not exist. Each attribute of
  # `value` and each check of the configuration (`confirm`) is read
  # after the check of each of them in `evaluation` passes. A
  # caisson top is evaluated with the check on, as in
  # `deferOptionCheck`, and reads them with their check.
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
