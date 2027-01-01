# SPDX-License-Identifier: MIT
#
# The consumer flake caller, built on call-flake.nix: minimal
# flake-output wiring over explicitly provided, already-wired inputs
# (no lock handling, no fetching). call-flake.nix is self-contained on
# purpose; see its header. `pins.flake-compat` reads the inputs of a
# flake.nix and flake.lock pair that Nix's flake evaluator does not
# evaluate, such as eval-data-dirs/flake-pins/dev-dependencies, which a
# flake-parts configuration nested in a top configuration takes as its
# `dependencies`. This file is the function itself.
let

  callFlake = builtins.import ./call-flake.nix;

  # Evaluate a consumer-style flake from source with explicitly
  # supplied inputs. The flake's inputs, those `inputs` declares and
  # each formal argument of `outputs` other than `self`, resolve by name:
  # `overrides` first, then `follows` chains through the other
  # resolved inputs, then `pool`; a name in `overrides` that the flake
  # does not declare is ignored with a warning, as Nix warns of an
  # `--override-input` that matches no input; anything else throws,
  # naming the input. The empty follows path, `follows = ""`, is the flake
  # itself, as in Nix. The self fixpoint and decoration (`inputs`, `outputs`,
  # `outPath`, `_type`) are handled by callFlake. Nothing is fetched:
  # URL-declared inputs must be supplied (test-only pins
  # conventionally come from an eval-data-dirs/flake-pins/<name>
  # flake). Locks, follows across unsupplied inputs, and sourceInfo
  # are not consulted or emulated.
  callConsumerFlake =
    {
      path,
      pool ? { },
      overrides ? { },
      # forwarded to the self attrset for subjects that use
      # sourceInfo attrs (lastModified, rev, ...)
      sourceInfo ? { },
    }:
    let
      flakeExpr = builtins.import (path + "/flake.nix");
      # Nix also takes an input from each formal argument of `outputs`
      # other than `self` that `inputs` does not declare, as an input
      # declared with no ref, so each such argument is declared as `{ }`.
      formals = builtins.removeAttrs (builtins.functionArgs (flakeExpr.outputs or (_: { }))) [ "self" ];
      declared = builtins.mapAttrs (_: _: { }) formals // flakeExpr.inputs or { };

      segments = s: builtins.filter (x: builtins.isString x && x != "") (builtins.split "/" s);

      missingFor =
        name: spec:
        builtins.throw ''
          callConsumerFlake: input `${name}` of ${builtins.toString path} is declared
          as ${
            if (builtins.isAttrs spec) && (spec ? follows) then
              "`follows = \"${spec.follows}\"`"
            else if (builtins.isAttrs spec) && (spec ? url) then
              "`url = \"${spec.url}\"`"
            else
              "an input"
          } but could not be resolved. Supply it via `pool` or `overrides`;
          nothing is fetched here.
        '';

      # The input that the follows path `followsPath` of the input
      # `name` names, as Nix resolves it: the empty path is the flake
      # itself, and any other path starts at an input of the flake and
      # steps into the inputs of each input it reaches. `following`
      # holds the inputs whose follows paths led here, so a cycle of
      # follows paths throws an error that names the input. A path
      # that reaches no input falls back to `pool`.
      followsOrPool =
        following: name: followsPath:
        let
          segs = segments followsPath;
          headName = builtins.head segs;
          base =
            if builtins.elem headName following then
              builtins.throw ''
                callConsumerFlake: input `${name}` of ${builtins.toString path} follows
                `${followsPath}`, and the follows paths of ${
                  builtins.concatStringsSep ", " (builtins.map (n: "`${n}`") following)
                } form a cycle.
              ''
            else if builtins.hasAttr headName declared then
              resolveName (following ++ [ headName ]) headName declared.${headName}
            else
              pool.${headName} or null;
          step = acc: seg: if acc == null then null else ((acc.inputs or { }).${seg} or null);
          followed = builtins.foldl' step base (builtins.tail segs);
        in
        if !builtins.isString followsPath then
          builtins.throw ''
            callConsumerFlake: input `${name}` of ${builtins.toString path} is declared
            with a follows path that is ${
              if builtins.isInt followsPath then "an" else "a"
            } ${builtins.typeOf followsPath}, not a string.
          ''
        else if segs == [ ] then
          result
        else if followed != null then
          followed
        else
          pool.${name} or (missingFor name { follows = followsPath; });

      resolveName =
        following: name: spec:
        if builtins.hasAttr name overrides then
          overrides.${name}
        else if (builtins.isAttrs spec) && (spec ? follows) then
          followsOrPool following name spec.follows
        else
          pool.${name} or (missingFor name spec);

      resolvedDeclared = builtins.mapAttrs (name: resolveName [ name ] name) declared;

      result = callFlake {
        src = path;
        inputs = resolvedDeclared;
        inherit sourceInfo;
      };

      # The names in `overrides` that the flake does not declare. Each
      # is ignored with a warning, as Nix warns of an `--override-input`
      # that matches no input.
      undeclaredOverrides = builtins.filter (name: !(builtins.hasAttr name declared)) (
        builtins.attrNames overrides
      );
      warnUndeclared =
        name:
        builtins.trace "warning: callConsumerFlake: `overrides` of ${builtins.toString path} has `${name}`, which the flake does not declare as an input, so it is ignored.";
    in
    builtins.foldl' (acc: name: warnUndeclared name acc) result undeclaredOverrides;

in
callConsumerFlake
