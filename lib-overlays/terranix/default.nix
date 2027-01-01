# SPDX-License-Identifier: MIT
#
# The terranix integration: it owns the `terranix` class and
# evaluates it with terranix's core, `core/default.nix` of the terranix
# source tree, which it imports, as the terranix flake's
# `terranixConfiguration` does. It does not evaluate the terranix flake,
# so the nixpkgs and the other inputs that flake pins take no part in
# the evaluation. A
# terranix configuration is a Terraform configuration written as
# modules, evaluated per system, once for each system its parent evaluates its children for,
# on the package set selected for it.
#
# Its output is `json`, the `config.tf.json` file Terraform reads,
# which is also the value: the integration writes that file as
# `terranixConfiguration` writes it, with the result of the core in its
# `passthru`. A configuration is
# published as `terranixConfigurations.<name>`, the name terranix's
# flake-parts module gives its configurations.
#
# terranix runs a separate module system on the library of its package
# set, so the modules receive the composed library as the `lib`
# argument while terranix merges and checks the options with the
# library of that package set. terranix returns only the configuration
# Terraform reads and its `_meta`, so caisson takes the values of the
# `caisson` options through `_meta.caisson` and the options themselves
# through `_meta.caissonOptions`, each a list that holds them.
{
  mkLibOverlay,
  ...
}:
{

  imports = [
    # The library of nixpkgs, which this overlay calls through the
    # composed library, imported by key so it is composed wherever
    # this is.
    ((mkLibOverlay ../nixpkgs-lib) // { key = "nixpkgs-lib"; })
    # What an integration is written from, imported by key so it is
    # composed wherever this integration is.
    ((mkLibOverlay ../integrations) // { key = "integrations"; })
  ];

  overlay =
    final: prev:
    let
      context = "caisson.terranix";

      resolveEcosystemSrc = final.caisson.integrations.resolveEcosystemSrc ecosystem;
      ecosystemAccountOf = final.caisson.integrations.ecosystemAccountOf ecosystem;
      ecosystem = {
        name = "terranix";
        context = "caisson.terranix";
        # The terranix flake or source tree holds terranix's core at
        # `core/default.nix`.
        holds = [ "core/default.nix" ];
      };

      # The tree of a source: its `outPath` for a flake. Only the tree
      # is used.
      pathOf = src: if builtins.isAttrs src then src.outPath else src;

      # The evaluator's call, on the lib and manifest the configuration is evaluated with:
      # terranix's core over the framework modules, the selection and
      # the configuration's module, on the package set selected for the
      # configuration. `ecosystemArgs`, which only the pattern of the
      # `WithEcosystemArgs` variant admits, is merged over the call
      # last; everything the core takes (`pkgs`, `modules`, `extraArgs`,
      # `strip_nulls`) can be set or replaced there.
      evaluate =
        args:
        { lib, manifest }:
        let
          selection = lib.caisson.integrations;
          src = pathOf (resolveEcosystemSrc {
            explicit = args.ecosystemSrc or null;
            inherit manifest;
          });

          name = manifest.name or null;
          inherit (manifest) system;
          what =
            if name != null then
              "the terranix configuration `${name}` for ${system}"
            else
              "this terranix configuration for ${system}";

          pkgSets = selection.pkgSetsForSystem { inherit context what; } manifest system;
          pkgs = selection.pkgSetOf { inherit context what; } manifest pkgSets;

          registry = lib.caisson.modules.terranix or { };
          frameworkModules = selection.frameworkModules "terranix" registry;
          moduleImports = selection.moduleImportsOf "terranix" { inherit lib manifest; } args;

          # The configuration's module: the module passed, else the
          # configuration registered under the configuration's name
          # (`configs/terranix/<name>`).
          configModule = selection.configModuleOf {
            inherit lib name;
            integration = "terranix";
            configModule = args.configModule or null;
          };

          # terranix returns the configuration with the keys Terraform
          # uses alone, and `_meta`, the metadata it passes through
          # without rendering it. The values of caisson's options are
          # passed there as `caisson`, and the options themselves as
          # `caissonOptions`. terranix merges `_meta` as `anything`,
          # which merges an attribute set into its attributes and a
          # function into a function whose result it merges again.
          # Forcing a value through that merge evaluates every attribute
          # beside the one forced, on each level of the path, so it would
          # evaluate the package sets and the child configurations
          # that caisson's options hold. Each value is passed in a list
          # of one element, which `anything` passes on unchanged.
          metaModule = selection.caissonModule {
            key = "caisson.terranix.meta";
            file = "caisson-terranix:meta";
            module =
              { config, options, ... }:
              {
                _file = "caisson-terranix:meta";
                _meta.caisson = [ config.caisson ];
                _meta.caissonOptions = [ options.caisson ];
              };
          };

          # A module that states a class other than `terranix`. The core
          # evaluates the modules without a class, so caisson checks the
          # class that each module it hands the core states, as the
          # module system checks it for an evaluation with a class.
          classChecked =
            module:
            let
              stated = selection.classOfModule module;
            in
            if stated == null || stated == "terranix" then
              module
            else
              selection.refusalModule ''
                caisson.terranix: the module `${module._file or "<unknown-file>"}` (class: "${stated}")
                cannot be imported into a configuration of the class "terranix".
              '';

          moduleList =
            frameworkModules
            ++ builtins.map classChecked (
              moduleImports registry ++ (if configModule == null then [ ] else [ configModule ])
            )
            ++ [ metaModule ];

          # The special arguments, and the module that refuses the
          # configuration where they name one caisson supplies.
          special =
            selection.ecosystemSpecialArgsOf
              {
                context = "caisson.terranix";
                attr = "extraArgs";
              }
              {
                inherit lib;
                _class = "terranix";
              }
              args;

          callArgsWith =
            extra: pkgs:
            {
              inherit pkgs;
              modules = moduleList ++ special.modules ++ extra;
              # terranix names the special arguments `extraArgs`. The
              # core evaluates the modules without a class, so `_class`
              # among them gives the modules the class of the
              # integration as `_class`, and caisson checks the classes
              # that the modules state (`classChecked`).
              extraArgs = special.value;
            }
            // selection.ecosystemArgsBeside { attr = "extraArgs"; } args;
          callArgs = callArgsWith [ ] pkgs;

          # The result of the core, `{ config; _meta; }`: the
          # configuration Terraform reads and terranix's metadata. The
          # core returns what it takes from the `config` of its
          # evaluation, which checks the definitions of the modules
          # whenever it is forced, and not the evaluation. `core` is what it
          # returns for the modules of the configuration, and caisson
          # takes its options from `_meta` of what it returns with the
          # check off (`deferOptionCheckOf`). A misspelled option fails
          # `value` where it is forced.
          #
          # The core evaluates the modules on the library of the package
          # set it is given (`pkgs.lib`). The call with the check off
          # gives it the library of the composition in a placeholder set
          # (`pkgSetPlaceholderWithLib`), and gives the modules the
          # package set of the call as `pkgs`, so caisson evaluates the
          # options of the configuration without the package set, and a
          # package set selection that fails fails `value` where it is
          # forced.
          deferred = selection.deferOptionCheckOf manifest (
            extra:
            import "${src}/core/default.nix" (
              if extra == [ ] then
                callArgs
              else
                callArgsWith (extra ++ [ (selection.pkgsArgumentModule callArgs.pkgs) ]) (
                  selection.pkgSetPlaceholderWithLib lib
                )
            )
          );
          core = deferred.checked;

          # The `config.tf.json` file, written on the package set of the
          # call as `terranixConfiguration` writes it, with the result
          # of the core in its `passthru`.
          value = ((callArgs.pkgs.formats.json { }).generate "config.tf.json" core.config).overrideAttrs {
            passthru = core;
          };
        in
        {
          inherit value;
          # Where terranix came from, as `src` was resolved.
          ecosystems.terranix = ecosystemAccountOf {
            explicit = args.ecosystemSrc or null;
            inherit manifest;
          };
          # What terranix's core received: terranix's module list, then
          # the modules of the composition.
          modules = [
            (final.caisson.integrations.ecosystemUnit {
              key = "terranix";
              project = "terranix";
              file = "core/default.nix";
            })
          ]
          ++ moduleList;
          # What Terraform reads: the `config.tf.json` file.
          outputs.json = value;
          # caisson's options and their values, from `_meta`. terranix
          # keeps the evaluated options to itself.
          config.caisson = builtins.head deferred.unchecked._meta.caisson;
          options.caisson = builtins.head deferred.unchecked._meta.caissonOptions;
          # The entry point returns no import graph of the modules, and
          # taking one from `value` would force the package set.
          graph = null;
          # The core checks the definitions of the configuration where
          # `_meta` of what it returns is forced, so the checks of the
          # configuration force it.
          confirm = builtins.seq core._meta;
        };

      # A terranix configuration is published as
      # `terranixConfigurations.<name>`, its `config.tf.json` file.
      exportsTo = {
        value = manifest: manifest.value;
        upstream.attrset = "terranixConfigurations";
      };

      configuration =
        args:
        final.caisson.integrations.mkModuleConfiguration {
          selection = {
            class = "terranix";
            inherit args;
          };
          type = "terranix";
          # A terranix configuration is evaluated per system: it has an
          # evaluation result for each system its parent evaluates its
          # children for.
          perSystem = true;
          defaultPkgs = args.defaultPkgs or null;
          inherit exportsTo;
          # Each evaluation result of a terranix configuration checks
          # that its `config.tf.json` file, the file Terraform reads,
          # builds.
          checks =
            { outputs, ... }:
            {
              json = {
                derivation = outputs.json;
                category = "build";
                description = "the `config.tf.json` file of the terranix configuration, which Terraform reads, builds";
              };
            };
          evaluate = evaluate args;
        };

      integration = final.caisson.integrations.mkIntegration {
        name = "terranix";
        class = "terranix";
        # A terranix configuration that is the top configuration, as a tool uses it:
        # the `config.tf.json` file, or the files by system where
        # the composition declares several systems.
        top = final.caisson.integrations.topValue;
        /**
          Builds a terranix configuration, a configuration of the
          `terranix` class.

          The result is a configuration, called with `{ name, parent }`.
          The configuration that declares it under
          `caisson.children.terranix.<name>` finalizes it, and
          `mkTopConfiguration` finalizes it in a top configuration. Special
          arguments go in `ecosystemArgs.extraArgs`, the name that
          terranix takes them by, through
          [`mkConfigurationWithEcosystemArgs`](lib.md#lib.caisson.terranix.mkConfigurationWithEcosystemArgs).

          # Inputs

          Takes an attribute set with these attributes:

          `configModule` (Null | Module; default `null`)

          : The configuration's module. When null, the configuration
            registered under its name in `configs/terranix`. A
            configuration with nothing registered under its name is
            refused. A top configuration whose `mkLib` call passes no `name` is
            not refused when nothing is registered for the integration,
            and has no config module. Pass `configModule = { };` for
            none.

          `ecosystemSrc` (Null | (AttrSet -> AttrSet); default `null`)

          : The terranix flake or source tree, as a function of the
            dependencies passed to `mkLib`, such as
            `dependencies: dependencies.terranix`. When null, it is
            resolved from the composition.

          `defaultPkgs` (Null | (AttrSet -> AttrSet); default `null`)

          : The package set selection for the configuration: a function
            that receives the package sets available where it is
            declared, by package config name, each for the system the
            configuration is evaluated for, and returns the set to run
            on. When null, the selection of the nearest configuration
            above applies, and the package set named `default` where
            none above selects.

          `moduleImports` (Null | (Lib -> [Module]); default `null`)

          : The selection from `lib.caisson.modules.terranix`, as a
            function of the library that the configuration is evaluated
            with. It replaces the default selection, which is every
            entry named `default` followed by what the configurations
            above add.

          `extraModuleImports` (Null | (Lib -> [Module]); default `null`)

          : Modules added to the selection, whichever it is.

          `excludedDefaultModuleImports` (Null | (Lib -> [Module]); default `null`)

          : Registered modules removed from the default selection,
            matched by registry key, such as
            `lib: [ lib.caisson.modules.terranix.<name> ]`. A module
            missing from the default selection is not an error. It
            removes nothing from `moduleImports`.

          `tags` (Null | [String]; default `null`)

          : The configuration's tags, in place of its default tags.

          `extraTags` (Null | [String]; default `null`)

          : Tags added to the tags, whichever apply.

          `excludedDefaultTags` (Null | [String]; default `null`)

          : Tags removed from the default tags. It removes nothing
            from `tags`.

          # Type

          ```
          mkConfiguration ::
            {
              configModule? :: Null | Module;
              ecosystemSrc? :: Null | (AttrSet -> AttrSet);
              defaultPkgs? :: Null | (AttrSet -> AttrSet);
              moduleImports? :: Null | (Lib -> [Module]);
              extraModuleImports? :: Null | (Lib -> [Module]);
              excludedDefaultModuleImports? :: Null | (Lib -> [Module]);
              tags? :: Null | [String];
              extraTags? :: Null | [String];
              excludedDefaultTags? :: Null | [String];
            }
            -> Configuration
          ```
        */
        mkConfiguration =
          {
            # The configuration's module. When absent, the configuration
            # registered under the configuration's name
            # (`lib.caisson.configs.terranix.<name>`). A configuration
            # with nothing registered under its name is refused. A
            # top configuration whose `mkLib` call passes no `name` is not
            # refused when nothing is registered for the integration,
            # and has no config module. Pass `configModule = { };` for
            # none. Further
            # modules of the class are selected with `moduleImports`,
            # from the registry.
            configModule ? null,
            # The terranix flake or source tree: a function of the
            # dependencies passed to mkLib that returns it,
            # `dependencies: dependencies.terranix`. When absent,
            # resolved from the composition's declarations.
            ecosystemSrc ? null,
            # The package set the configuration runs on: a function
            # that receives the package sets available where it is
            # declared, by package config name, each for the system the
            # configuration is evaluated for, and returns the set to run on. When
            # absent, the selection of the nearest configuration above,
            # and the set named `default` where none above selects.
            defaultPkgs ? null,
            # The selection over the terranix class of the registry. It
            # replaces the default of the class, which is every entry
            # named `default` followed by what the configurations
            # above added.
            moduleImports ? null,
            # A selection added to that selection, whichever it is.
            extraModuleImports ? null,
            # Registered modules removed from the default selection of
            # the terranix class, matched by registry key: a function of
            # the configuration's lib,
            # `lib: [ lib.caisson.modules.terranix.<name> ]`. Naming a
            # module the default does not hold is not an error. It does
            # not remove a module beside `moduleImports`.
            excludedDefaultModuleImports ? null,
            # The tags of the configuration, a list of strings, in place
            # of its default tags.
            tags ? null,
            # Tags added to the tags, whichever apply.
            extraTags ? null,
            # Tags removed from the default tags. It does not remove a tag beside
            # `tags`.
            excludedDefaultTags ? null,
          }@args:
          configuration args;
        /**
          [`mkConfiguration`](lib.md#lib.caisson.terranix.mkConfiguration)
          with `ecosystemArgs`, which is merged last over the terranix
          core call (`pkgs`, `modules`, `extraArgs`, `strip_nulls`). Its
          `extraArgs`, the special arguments that terranix takes, join
          the special arguments that caisson supplies, `lib` and
          `_class`, and may not reuse those names.

          # Inputs

          Takes an attribute set with the attributes of
          `mkConfiguration`, and `ecosystemArgs`:

          `configModule` (Null | Module; default `null`)

          : As for `mkConfiguration`.

          `ecosystemSrc` (Null | (AttrSet -> AttrSet); default `null`)

          : As for `mkConfiguration`.

          `defaultPkgs` (Null | (AttrSet -> AttrSet); default `null`)

          : As for `mkConfiguration`.

          `moduleImports` (Null | (Lib -> [Module]); default `null`)

          : As for `mkConfiguration`.

          `extraModuleImports` (Null | (Lib -> [Module]); default `null`)

          : As for `mkConfiguration`.

          `excludedDefaultModuleImports` (Null | (Lib -> [Module]); default `null`)

          : As for `mkConfiguration`.

          `tags` (Null | [String]; default `null`)

          : As for `mkConfiguration`.

          `extraTags` (Null | [String]; default `null`)

          : As for `mkConfiguration`.

          `excludedDefaultTags` (Null | [String]; default `null`)

          : As for `mkConfiguration`.

          `ecosystemArgs` (Null | AttrSet; default `null`)

          : The arguments of the terranix core call, merged over the
            call that caisson composes.

          # Type

          ```
          mkConfigurationWithEcosystemArgs ::
            {
              configModule? :: Null | Module;
              ecosystemSrc? :: Null | (AttrSet -> AttrSet);
              defaultPkgs? :: Null | (AttrSet -> AttrSet);
              moduleImports? :: Null | (Lib -> [Module]);
              extraModuleImports? :: Null | (Lib -> [Module]);
              excludedDefaultModuleImports? :: Null | (Lib -> [Module]);
              tags? :: Null | [String];
              extraTags? :: Null | [String];
              excludedDefaultTags? :: Null | [String];
              ecosystemArgs? :: Null | AttrSet;
            }
            -> Configuration
          ```
        */
        mkConfigurationWithEcosystemArgs =
          {
            configModule ? null,
            ecosystemSrc ? null,
            defaultPkgs ? null,
            moduleImports ? null,
            extraModuleImports ? null,
            excludedDefaultModuleImports ? null,
            tags ? null,
            extraTags ? null,
            excludedDefaultTags ? null,
            ecosystemArgs ? null,
          }@args:
          configuration args;
      };
    in
    {
      caisson = (prev.caisson or { }) // {
        terranix =
          let
            prevNs = (prev.caisson or { }).terranix or { };
          in
          prevNs
          // integration.namespace
          // {
            types = (prevNs.types or { }) // integration.namespace.types;
          };
      };
    };

}
