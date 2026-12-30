# SPDX-License-Identifier: MIT
#
# The ecosystem arguments of a `...WithEcosystemArgs` entry point and
# their account, and `mkEvaluation`, a helper that composes an
# evaluator call from `compose` and `evaluate`. No integration uses
# `mkEvaluation`.
{
  final,
  closure-lib,
  h,
}:
let
  inherit (h)
    positionOf
    refusalModule
    ;
in
{
  # The arguments a configuration, constructed with `args`, handed
  # to its evaluator as it gave them, as its manifest records them
  # in `evaluatorArgs`. The `WithEcosystemArgs` variant takes
  # `ecosystemArgs`, which the integration merges over the
  # evaluator's call last. When the configuration gave it, the
  # record holds under `ecosystemArgs`:
  #
  # - `names`: the names of the attributes it gave;
  # - `position`: where the configuration gave it, the file and
  #   line number.
  #
  # The record holds the names alone, since a value may be a
  # function or a whole package set. A configuration that gave
  # none records `{ }`.
  evaluatorArgsAccountOf =
    args:
    let
      accountOf =
        argument:
        let
          given = args.${argument} or null;
          position = positionOf (builtins.unsafeGetAttrPos argument args);
        in
        if given == null then
          [ ]
        else
          [
            {
              name = argument;
              value = {
                names = builtins.attrNames given;
                inherit position;
              };
            }
          ];
    in
    builtins.listToAttrs (accountOf "ecosystemArgs");

  /**
    An evaluation's special arguments, for an integration whose
    evaluator takes special arguments.

    `ecosystemSpecialArgsOf { context, attr } supplied args` joins
    `supplied` with the special arguments that the `WithEcosystemArgs`
    variant gives in `args.ecosystemArgs.${attr}`. `supplied` is the
    special arguments that the integration hands its ecosystem's
    modules. Its names include `lib`. The result holds `value`, the
    special arguments to hand the evaluator, and `modules`, the modules
    to add to the evaluation.

    A name in `ecosystemArgs.${attr}` that `supplied` also holds is
    refused. For example, `specialArgs.lib` would take the constructors
    away from every module while it looks like a lib. For a refused
    name, `value` holds what the integration supplies, and `modules`
    holds a `refusalModule`. The refusal message names the entry point
    and the refused names, and it says how else to pass the value.
    `context` gives the entry point. The configuration is evaluated as
    it would be without the name. That is enough to find its child
    configurations, and only its outputs fail. `modules` is empty when
    nothing is refused.

    # Inputs

    The first argument is an attribute set with these attributes:

    `context` (String; _required_)

    : The entry point, which the refusal message names.

    `attr` (String; default `"specialArgs"`)

    : The name the evaluator takes its special arguments under:
      `specialArgs` for eval-config, and `extraSpecialArgs` for
      home-manager.

    The other arguments follow it:

    `supplied` (AttrSet)

    : The special arguments that the integration hands its ecosystem's
      modules.

    `args` (AttrSet)

    : The entry point's arguments, as its pattern admitted them.

    # Type

    ```
    ecosystemSpecialArgsOf ::
      {
        context :: String;
        attr? :: String;
      }
      -> AttrSet
      -> AttrSet
      -> {
        value :: AttrSet;
        modules :: [Module];
      }
    ```

    # Examples

    The treefmt-nix integration passes `value` as `specialArgs` to its
    `lib.evalModules` call, and adds `modules` to the modules in that
    call:

    ```nix
    let
      special = ecosystemSpecialArgsOf {
        context = "lib.caisson.treefmt-nix.mkConfigurationWithEcosystemArgs";
      } (upstreamSpecialArgs // { inherit lib; }) args;
    in
    lib.evalModules (
      {
        class = "treefmt";
        specialArgs = special.value;
        modules = treefmt.submodule-modules ++ moduleList ++ special.modules;
      }
      // ecosystemArgsBeside { } args
    )
    ```
  */
  ecosystemSpecialArgsOf =
    {
      context,
      attr ? "specialArgs",
    }:
    supplied: args:
    let
      ecosystemArgs = if (args.ecosystemArgs or null) == null then { } else args.ecosystemArgs;
      given = ecosystemArgs.${attr} or { };
      clashes = builtins.filter (name: supplied ? ${name}) (builtins.attrNames given);
    in
    {
      value = given // supplied;
      modules =
        if clashes == [ ] then
          [ ]
        else
          [
            (refusalModule ''
              ${context}: `ecosystemArgs.${attr}` names ${
                builtins.concatStringsSep ", " (builtins.map (name: "`${name}`") clashes)
              }, which caisson supplies to the modules of the configuration. Pass the value
              another way: a fact through a lib overlay entry, a module argument through
              `_module.args` in a module.
            '')
          ];
    };

  /**
    An entry point's `ecosystemArgs` without the special arguments,
    which `ecosystemSpecialArgsOf` joins.

    `ecosystemArgsBeside { attr } args` is `args.ecosystemArgs` without
    `attr`. The integration merges it over the evaluator's call, last.
    It is `{ }` when the configuration gave no `ecosystemArgs`.

    # Inputs

    The first argument is an attribute set with this attribute:

    `attr` (String; default `"specialArgs"`)

    : The name the evaluator takes its special arguments under, as
      given to `ecosystemSpecialArgsOf`.

    The other argument follows it:

    `args` (AttrSet)

    : The entry point's arguments, as its pattern admitted them.

    # Type

    ```
    ecosystemArgsBeside ::
      {
        attr? :: String;
      }
      -> AttrSet
      -> AttrSet
    ```

    # Examples

    ```nix
    ecosystemArgsBeside { } {
      ecosystemArgs = {
        specialArgs = {
          inherit inputs;
        };
        check = false;
      };
    }
    => { check = false; }
    ```
  */
  ecosystemArgsBeside =
    {
      attr ? "specialArgs",
    }:
    args:
    if (args.ecosystemArgs or null) == null then
      { }
    else
      builtins.removeAttrs args.ecosystemArgs [ attr ];

  /**
    A helper that composes an evaluator call from `compose` and
    `evaluate`.

    No integration uses `mkEvaluation`. Each integration's entry points
    hand their arguments to its configuration constructor. A function
    built with `mkEvaluation { compose, evaluate }` passes `compose` the
    arguments that the entry point pattern admitted. `compose` returns
    an attribute set that holds `ecosystemArgs`, the arguments to the
    evaluator call, as the
    integration composed them. The set also holds anything that
    `evaluate` needs, such as the resolved source. `mkEvaluation` then
    calls `evaluate` with that set and the call to make. Only the
    `WithEcosystemArgs` variant admits `ecosystemArgs` in its pattern.
    When the arguments include `ecosystemArgs`, it is merged over the
    composed call unchanged, last.

    The pattern is the whole check. Each entry point is a function of
    an attribute set pattern with no `...`. So Nix matches the call
    against the pattern before the body runs. A missing or unexpected
    argument is a Nix error, named after the entry point and raised
    where the entry point is called, with no caisson frame above it.
    Required arguments are bare in the pattern, and optional arguments
    default to `null`.
    The composition supplies a value for an omitted argument.
    `builtins.functionArgs` reads a signature back as data.

    # Inputs

    The first argument is an attribute set with these attributes:

    `compose` (AttrSet -> AttrSet; _required_)

    : Takes the entry point's arguments and returns an attribute set
      that holds `ecosystemArgs`, beside anything that `evaluate`
      needs.

    `evaluate` (AttrSet -> AttrSet -> a; _required_)

    : Takes what `compose` returned and the evaluator call to make, and
      returns the evaluation.

    The other argument follows it:

    `args` (AttrSet)

    : The entry point's arguments, as its pattern admitted them.

    # Type

    ```
    mkEvaluation ::
      {
        compose :: AttrSet -> AttrSet;
        evaluate :: AttrSet -> AttrSet -> a;
      }
      -> AttrSet
      -> a
    ```

    # Examples

    ```nix
    mkEvaluation {
      compose = args: {
        ecosystemArgs = {
          modules = [ args.configModule ];
        };
      };
      evaluate = composed: call: lib.evalModules call;
    } { configModule = ./configuration.nix; }
    => lib.evalModules { modules = [ ./configuration.nix ]; }
    ```
  */
  mkEvaluation =
    { compose, evaluate }:
    args:
    let
      composed = compose args;
    in
    evaluate composed (
      composed.ecosystemArgs // (if (args.ecosystemArgs or null) == null then { } else args.ecosystemArgs)
    );
}
