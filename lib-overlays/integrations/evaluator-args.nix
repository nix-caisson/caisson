# SPDX-License-Identifier: MIT
#
# The evaluator call of an entry point: `mkEvaluation`, the ecosystem
# arguments of a `...WithEcosystemArgs` entry point, and their account.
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

  # The special arguments of an evaluation: `supplied`, those the
  # integration hands its ecosystem's modules (`lib` first among
  # them), joined by those the `WithEcosystemArgs` variant gives
  # under `attr` of its `ecosystemArgs`, the name the evaluator
  # takes them under (`specialArgs` for eval-config,
  # `extraSpecialArgs` for home-manager). A name the integration
  # supplies is refused: `specialArgs.lib` would take the
  # constructors away from every module while looking like a lib.
  # `context` names the entry point for the message.
  #
  # The result holds `value`, the special arguments to hand the
  # evaluator, and `modules`, the modules to add to the modules of
  # the evaluation. For a refused name, `value` holds what the
  # integration supplies, and `modules` holds a `refusalModule`
  # with the refusal: the configuration is evaluated as it would
  # be without the name, which is enough to find its child
  # configurations, and its outputs alone fail. `modules` is empty
  # where nothing is refused.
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

  # The `ecosystemArgs` of `args` without `attr`, the special
  # arguments `ecosystemSpecialArgsOf` has already joined: what the
  # integration merges over the evaluator's call last. `{ }` when
  # the configuration gave none.
  ecosystemArgsBeside =
    {
      attr ? "specialArgs",
    }:
    args:
    if (args.ecosystemArgs or null) == null then
      { }
    else
      builtins.removeAttrs args.ecosystemArgs [ attr ];

  # The body of both entry points, from the caisson arguments a
  # pattern admitted: `compose` takes them and returns an attrset
  # holding `ecosystemArgs`, the evaluator's call as composed,
  # beside whatever `evaluate` needs; `evaluate` takes that attrset
  # and the call to make. `ecosystemArgs`, which only the pattern
  # of the `WithEcosystemArgs` variant admits, is merged over the composed call verbatim,
  # last.
  mkEvaluation =
    { compose, evaluate }:
    args:
    let
      composed = compose args;
    in
    evaluate composed (composed.ecosystemArgs // (args.ecosystemArgs or { }));
}
