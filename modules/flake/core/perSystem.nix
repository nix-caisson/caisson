# SPDX-License-Identifier: MIT
#
# The checks of a flake, for each system of its `systems`: the
# entries of flake-parts' `checks`, and `caisson.checks` beside them.
# A third-party flake-parts module defines its checks in `checks`, as
# treefmt-nix defines `checks.treefmt`. An entry of `caisson.checks`
# without a `derivation` annotates the entry of `checks` of the same
# name, or the default check of that name of the flake-parts
# integration. An entry with a `derivation` declares a check, which is
# defined in `checks` as well, so `nix flake check` builds it. The
# flake-parts integration records the declarations of each system in
# the `checks` of the manifest of the flake.
#
# The check of definitions of options that do not exist
# (`_module.check`) of `perSystem` follows that of the flake. caisson
# takes the checks of a flake nested in a top configuration from an
# evaluation of the flake with the check off, so the checks of a
# flake whose `perSystem` defines an option that does not exist are
# listed, and fail where they are forced
# (`lib.caisson.integrations.deferOptionCheckFollowing`).
{ lib, config, ... }:
let
  flakeCheck = config._module.check;

  # The `packages` output of the flake, as the flake-parts integration
  # uses it to name its default checks
  # (lib-overlays/flake-parts/default.nix).
  flakePackages = (config.processedFlake or config.flake).packages or { };
in
{
  perSystem =
    {
      config,
      options,
      system,
      ...
    }:
    let
      integrations = lib.caisson.integrations;

      declared = integrations.checkDeclarationsOf {
        option = options.caisson.checks;
        value = config.caisson.checks;
      };

      # The names of the default checks of the flake-parts integration
      # for this system: `<name>-package` for each package of the
      # `packages` output. They are computed from the names of the packages,
      # which no definition of `checks` decides.
      defaultNames = lib.genAttrs (builtins.map (name: "${name}-package") (
        builtins.attrNames (flakePackages.${system} or { })
      )) (_: null);

      # The file the module system records for the definition of
      # `checks` that the module `caisson.flake-parts.checkEntries`
      # makes from `caisson.checks`. No other definition of `checks` is
      # made in this file.
      entriesFile = toString ./perSystem.nix;

      # The definitions of `checks` that other modules make, and
      # whether one of them defines the entry `name`.
      otherDefinitions = builtins.filter (
        definition: definition.file != entriesFile
      ) options.checks.definitionsWithLocations;
      definedElsewhere =
        name:
        builtins.any (
          definition: builtins.isAttrs definition.value && definition.value ? ${name}
        ) otherDefinitions;
      codeElsewhere = integrations.definitionCodeOf { definitionsWithLocations = otherDefinitions; };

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
            code = codeElsewhere name;
            top = null;
            option = "checks.${name}";
            refusal = null;
          });

      # An entry of `caisson.checks` without a `derivation` annotates
      # the entry of `checks` of the same name that another module
      # defines: it takes the derivation of that entry, and names its
      # option, `checks.<name>`, in `option`. An annotation of a name
      # no other module defines in `checks` keeps a null `derivation`:
      # the integration refuses it unless it declares a default check
      # of that name. An entry with a `top` annotates nothing: it
      # declares the checks of a test top configuration, and an entry of
      # `checks` of the same name is refused beside it. The entry
      # carries the message in `refusal`, and the integration lists the
      # checks of the test top configuration and refuses each where it is
      # forced. The `enable`, `top`, and `description` of the entry are
      # those of the declaration, so the integration lists the checks
      # without forcing its `derivation`.
      annotated =
        name: declaration:
        let
          annotates = declaration.top == null && declaration.derivation == null && definedElsewhere name;
        in
        if declaration.unreadable or false then
          declaration
        else
          declaration
          // {
            derivation = if annotates then config.checks.${name} else declaration.derivation;
            category = if annotates && declaration.category == null then "build" else declaration.category;
            code = if annotates then codeElsewhere name ++ declaration.code else declaration.code;
            option = if annotates then "checks.${name}" else null;
            refusal =
              if declaration.top != null && definedElsewhere name then
                ''
                  caisson: `perSystem.caisson.checks.${name}`, defined at ${integrations.showCode declaration.code},
                  sets a `top`, and `checks.${name}` is defined as well. An entry with a `top`
                  declares the checks of a test top configuration under `${name}-`, so it annotates
                  no entry of `checks`. Declare the test top configuration under another name.
                ''
              else
                null;
          };
    in
    {
      options.caisson.checks = lib.mkOption {
        type = lib.types.attrsOf lib.caisson.types.check;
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
          the derivation is defined in `checks` under the same name. An
          entry without a `derivation` annotates the entry of `checks` of
          the same name, which another module defines, or the default
          check of that name: it gives the check a `category` and a
          `description`, or turns it off with `enable = false`. An entry
          of `checks` that no entry here annotates is a check of the
          category `build`.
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
          definitions that declare it. An entry of `checks` that no
          entry of `caisson.checks` with a `derivation` defines also
          names its option, `checks.<name>`, in `option`. An entry with a
          `top` whose name an entry of `checks` also has carries the
          message that refuses it in `refusal`.
        '';
      };

      # Each entry of `caisson.checks` with `enable = true` and no
      # `top`, whose name is not that of a default check of the
      # flake-parts integration, defines the entry of `checks` of the
      # same name. The names of `checks` are therefore computed from the
      # names and the `enable` and `top` of the entries and the names of
      # the packages of the flake, and not from a `derivation`. The
      # value has the lowest priority, so the definition of another
      # module replaces it, and an annotation of the check of another
      # module adds nothing. An annotation of a default check defines
      # nothing in `checks`. Where no other module defines the name,
      # the value is the `derivation` of the entry, or a message that
      # says the entry has none.
      imports = [
        {
          key = "caisson.flake-parts.checkEntries";
          _file = entriesFile;
          config.checks =
            builtins.mapAttrs
              (
                name: entry:
                lib.mkOverride 2000 (
                  if entry.derivation != null then
                    entry.derivation
                  else
                    throw ''
                      caisson: `checks.${name}` of the flake has no value: `perSystem.caisson.checks.${name}`
                      sets no `derivation`, so it annotates the check `${name}`, and no other module
                      defines `checks.${name}` and the flake-parts integration declares no default
                      check `${name}`. Give the entry a `derivation` and a `category` to declare a
                      check.
                    ''
                )
              )
              (
                lib.filterAttrs (
                  name: entry:
                  !(entry.unreadable or false) && entry.enable && entry.top == null && !(defaultNames ? ${name})
                ) declared
              );
        }
      ];

      config = {
        _module.check = lib.mkDefault flakeCheck;
        caisson.checkDeclarations = plain // builtins.mapAttrs annotated declared;
      };
    };
}
