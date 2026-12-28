# SPDX-License-Identifier: MIT
#
# The checks of a flake, for each system of its `systems`: the
# entries of flake-parts' `checks`, and `caisson.checks` beside them.
# A third-party flake-parts module defines its checks in `checks`, as
# treefmt-nix defines `checks.treefmt`. An entry of `caisson.checks`
# without a `derivation` annotates the entry of `checks` of the same
# name, and an entry with a `derivation` declares a check. The
# flake-parts integration records the declarations of each system in
# the `checks` of the manifest of the flake, and the flake publishes
# them in its `checks` output (modules/flake/core/caisson/exports.nix).
#
# This module defines nothing in `checks`, so the names of `checks` are
# the names other modules define, and the checks are listed from them
# and from the names and the `enable` and `top` of the entries of
# `caisson.checks`, without reading a `derivation`.
#
# The check of definitions of options that do not exist
# (`_module.check`) of `perSystem` follows that of the flake. caisson
# reads the checks of a flake nested in a caisson top from an
# evaluation of the flake with the check off, so the checks of a
# flake whose `perSystem` defines an option that does not exist are
# listed, and fail where they are read
# (`lib.caisson.integrations.deferOptionCheckFollowing`).
{ lib, config, ... }:
let
  flakeCheck = config._module.check;
in
{
  perSystem =
    { config, options, ... }:
    let
      integrations = lib.caisson.integrations;

      declared = integrations.checkDeclarationsOf {
        option = options.caisson.checks;
        value = config.caisson.checks;
      };

      # The entries of `checks` that no entry of `caisson.checks`
      # shares a name with: the checks other modules define. Each
      # names its option, `checks.<name>`, for the messages of the
      # integration.
      plain =
        lib.genAttrs (builtins.filter (name: !(declared ? ${name})) (builtins.attrNames config.checks))
          (name: {
            derivation = config.checks.${name};
            category = "build";
            description = null;
            enable = true;
            code = integrations.definitionCodeOf options.checks name;
            top = null;
            option = "checks.${name}";
            refusal = null;
          });

      # An entry of `caisson.checks` without a `derivation` annotates
      # the entry of `checks` of the same name that another module
      # defines: it takes the derivation of that entry, and names its
      # option, `checks.<name>`, in `option`. An annotation of a name
      # `checks` does not hold keeps a null `derivation`: the
      # integration refuses it unless it declares a default check of
      # that name. An entry with a `top` annotates nothing: it declares
      # the checks of a test caisson top, and an entry of `checks` of
      # the same name is refused beside it. The entry carries the
      # message in `refusal`, and the integration lists the checks of
      # the test caisson top and refuses each where it is read. The
      # `enable`, `top`, and `description` of the entry are those of
      # the declaration, so the integration lists the checks without
      # reading its `derivation`.
      annotated =
        name: declaration:
        let
          annotates = declaration.top == null && declaration.derivation == null && config.checks ? ${name};
        in
        if declaration.unreadable or false then
          declaration
        else
          declaration
          // {
            derivation = if annotates then config.checks.${name} else declaration.derivation;
            category = if annotates && declaration.category == null then "build" else declaration.category;
            code =
              if annotates then
                integrations.definitionCodeOf options.checks name ++ declaration.code
              else
                declaration.code;
            option = if annotates then "checks.${name}" else null;
            refusal =
              if declaration.top != null && config.checks ? ${name} then
                ''
                  caisson: `perSystem.caisson.checks.${name}`, defined at ${integrations.showCode declaration.code},
                  sets a `top`, and `checks.${name}` is defined as well. An entry with a `top`
                  declares the checks of a test caisson top under `${name}-`, so it annotates
                  no entry of `checks`. Declare the test caisson top under another name.
                ''
              else
                null;
          };
    in
    {
      options.caisson.checks = lib.mkOption {
        type = lib.types.attrsOf lib.caisson-core.types.check;
        default = { };
        example = lib.literalExpression ''
          {
            treefmt.category = "format";
            debug-disabled = {
              derivation = pkgs.runCommand "debug-disabled" { } "touch $out";
              category = "eval";
              description = "the debug output is not published";
            };
          }
        '';
        description = ''
          The checks of the flake for this system, by name. An entry with
          a `derivation` declares a check: it names its `category`, and
          the flake publishes the derivation in its `checks` output under
          the same name. An entry without a `derivation` annotates the
          entry of `checks` of the same name, which another module
          defines: it gives the check a `category` and a `description`, or
          turns it off with `enable = false`. An entry of `checks` that no
          entry here annotates is a check of the category `build`.
        '';
      };

      options.caisson.checkDeclarations = lib.mkOption {
        type = lib.types.raw;
        internal = true;
        readOnly = true;
        description = ''
          The checks of the flake for this system, by name, as the
          flake-parts integration records them: the entries of `checks`
          and of `caisson.checks`, each with its `derivation`, `category`,
          `description`, `enable` and `code`, the positions of the
          definitions that declare it. An entry whose derivation an entry
          of `checks` defines also names its option, `checks.<name>`, in
          `option`. An entry with a `top` whose name an entry of `checks`
          also has carries the message that refuses it in `refusal`.
        '';
      };

      config = {
        _module.check = lib.mkDefault flakeCheck;
        caisson.checkDeclarations = plain // builtins.mapAttrs annotated declared;
      };
    };
}
