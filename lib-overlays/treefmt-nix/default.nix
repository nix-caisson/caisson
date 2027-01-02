# SPDX-License-Identifier: MIT
#
# The treefmt-nix integration: it owns the `treefmt` class, the class of
# treefmt-nix's modules. A treefmt-nix configuration is the formatters of a
# source tree: `programs.<name>.enable` and `settings`, as treefmt-nix writes
# them. It is evaluated per system, once for each system its parent evaluates
# its children for, on the package set selected for it.
#
# treefmt-nix evaluates its modules with `evalModules` on the library of
# a nixpkgs. caisson evaluates them with an `evalModules` call of caisson, on the
# composed library, over the modules treefmt-nix publishes for a
# configuration embedded in another, `submodule-modules`, with `pkgs`
# set to the selected package set. Those modules need treefmt-nix's
# special arguments, which treefmt-nix publishes only inside the type
# its `submoduleWith` returns, so caisson takes them from that type.
#
# The outputs are what treefmt-nix builds: `wrapper`, treefmt with its
# configuration, which `nix fmt` runs; `configFile`, the `treefmt.toml`;
# `programs`, the formatters by name; and `check`, the function that
# takes a source tree and builds a derivation that fails when the tree
# is not formatted. An exported configuration is published as its
# wrapper in `configurations.treefmt-nix.<name>`, and from there in
# `formatter.<system>`, which `nix fmt` evaluates. That output takes the
# one exported configuration and refuses a second. A top configuration
# with a root (`mkLib`'s `root`) that exports a treefmt-nix configuration
# has the check `treefmt`, of the category `format`: the `check` of that
# configuration over the root,
# which fails with the refusal where `formatter` refuses. The top
# configuration gathers that check into its `checks`, which `nix flake check`
# builds.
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
      context = "caisson.treefmt-nix";

      resolveEcosystemSrc = final.caisson.integrations.resolveEcosystemSrc ecosystem;
      ecosystemAccountOf = final.caisson.integrations.ecosystemAccountOf ecosystem;
      ecosystem = {
        name = "treefmt-nix";
        context = "caisson.treefmt-nix";
        # The treefmt-nix flake or source tree, whose `default.nix` is
        # its library, which imports the options of `module-options.nix`.
        holds = [
          "default.nix"
          "module-options.nix"
        ];
      };

      # The library of a treefmt-nix source, which builds the module
      # evaluation from `submodule-modules` and `submoduleWith`.
      libraryOf =
        src:
        let
          library = import (if builtins.isAttrs src then src.outPath else src);
        in
        if library ? submodule-modules && library ? submoduleWith then
          library
        else
          throw "${context}: the treefmt-nix source is not a treefmt-nix flake or source tree, whose default.nix has `submodule-modules` and `submoduleWith`.";

      evaluate =
        args:
        { lib, manifest }:
        let
          selection = lib.caisson.integrations;
          treefmt = libraryOf (resolveEcosystemSrc {
            explicit = args.ecosystemSrc or null;
            inherit manifest;
          });

          name = manifest.name or null;
          inherit (manifest) system;
          what =
            if name != null then
              "the treefmt-nix configuration `${name}` for ${system}"
            else
              "this treefmt-nix configuration for ${system}";

          pkgSets = selection.pkgSetsForSystem { inherit context what; } manifest system;
          pkgs = selection.pkgSetOf { inherit context what; } manifest pkgSets;

          registry = lib.caisson.modules.treefmt or { };
          frameworkModules = selection.frameworkModules "treefmt" registry;
          moduleImports = selection.moduleImportsOf "treefmt" { inherit lib manifest; } args;

          # The configuration's module: the module passed, else the
          # configuration registered under the configuration's name
          # (`configs/treefmt-nix/<name>`).
          configModule = selection.configModuleOf {
            inherit lib name;
            integration = "treefmt-nix";
            configModule = args.configModule or null;
          };

          # treefmt-nix's special arguments, from the type its
          # `submoduleWith` returns.
          upstreamSpecialArgs = (treefmt.submoduleWith lib { }).functor.payload.specialArgs;

          moduleList = [
            (selection.caissonModule {
              key = "caisson.treefmt.pkgSet";
              file = "caisson-treefmt:pkgs";
              module = {
                _file = "caisson-treefmt:pkgs";
                inherit pkgs;
              };
            })
          ]
          ++ frameworkModules
          ++ moduleImports registry
          ++ (if configModule == null then [ ] else [ configModule ]);

          deferred = final.caisson.integrations.deferOptionCheck manifest evaluation;
          inherit (deferred) value;
          # The special arguments, and the module that refuses the
          # configuration where they name one caisson supplies.
          special = selection.ecosystemSpecialArgsOf {
            context = "caisson.treefmt-nix";
          } (upstreamSpecialArgs // { inherit lib; }) args;
          evaluation = lib.evalModules (
            {
              class = "treefmt";
              specialArgs = special.value;
              modules = treefmt.submodule-modules ++ moduleList ++ special.modules;
            }
            // selection.ecosystemArgsBeside { } args
          );
          inherit (value.config) build;
        in
        {
          inherit (deferred)
            value
            config
            options
            graph
            confirm
            ;
          # Where treefmt-nix came from, as `treefmt` was resolved.
          ecosystems.treefmt-nix = ecosystemAccountOf {
            explicit = args.ecosystemSrc or null;
            inherit manifest;
          };
          # What evalModules received: treefmt-nix's module list, then
          # the modules of the composition, or the modules that
          # `ecosystemArgs` gives in place of both.
          modules = selection.evaluatedModulesOf { } args (
            [
              (final.caisson.integrations.ecosystemUnit {
                key = "treefmt-nix";
                project = "treefmt-nix";
                file = null;
              })
            ]
            ++ moduleList
          );
          outputs = {
            inherit (build)
              wrapper
              configFile
              programs
              check
              ;
          };
        };

      # A configuration is published as its wrapper, which `nix fmt`
      # evaluates from `formatter.<system>`. That output holds one
      # configuration per system. A top configuration with a root
      # checks the root with the configuration that output takes, as
      # the check `treefmt`, so `nix flake check` fails when the tree
      # is not formatted.
      exportsTo = {
        value = manifest: manifest.outputs.wrapper;
        upstream = {
          attrset = "formatter";
          single = true;
          bySystem = true;
          rootChecks =
            { manifest, root, ... }:
            {
              treefmt = {
                derivation = manifest.outputs.check root;
                category = "format";
                description = "the source tree of the top configuration is formatted as the treefmt-nix configuration in `formatter` formats it";
              };
            };
        };
      };

      configuration =
        args:
        final.caisson.integrations.mkModuleConfiguration {
          selection = {
            class = "treefmt";
            inherit args;
          };
          type = "treefmt-nix";
          # A treefmt-nix configuration is evaluated per system: it has an
          # evaluation result for each system its parent evaluates its
          # children for.
          perSystem = true;
          defaultPkgs = args.defaultPkgs or null;
          inherit exportsTo;
          evaluate = evaluate args;
        };

      integration = final.caisson.integrations.mkIntegration {
        name = "treefmt-nix";
        class = "treefmt";
        # A treefmt-nix configuration that is the top configuration, as a tool uses it: the
        # evaluation result, or the evaluation results by system where
        # the composition declares several systems.
        top = final.caisson.integrations.topValue;
        /**
          Builds a treefmt-nix configuration, a configuration of the
          `treefmt` class that declares the formatters for a source
          tree.

          The result is a configuration, called with `{ name, parent }`.
          The configuration that declares it under
          `caisson.children.treefmt-nix.<name>` finalizes it, and
          `mkTopConfiguration` finalizes it in a top configuration.

          # Inputs

          Takes an attribute set with these attributes:

          `configModule` (Null | Module; default `null`)

          : The configuration's module. When null, the configuration
            registered under its name in `configs/treefmt-nix`. A
            configuration with nothing registered under its name is
            refused. A top configuration whose `mkLib` call passes no `name` is
            not refused when nothing is registered for the integration,
            and has no config module. Pass `configModule = { };` for
            none.

          `ecosystemSrc` (Null | (AttrSet -> AttrSet); default `null`)

          : The treefmt-nix flake or source tree, as a function of the
            dependencies passed to `mkLib`, such as
            `dependencies: dependencies.treefmt-nix`. When null, it is
            resolved from the composition under the name
            `treefmt-nix`.

          `defaultPkgs` (Null | (AttrSet -> AttrSet); default `null`)

          : The package set selection for the configuration: a function
            that receives the package sets available where it is
            declared, by package config name, each for the system the
            configuration is evaluated for, and returns the set to run
            on. When null, the selection of the nearest configuration
            above applies, and the package set named `default` where
            none above selects.

          `moduleImports` (Null | (Lib -> [Module]); default `null`)

          : The selection from `lib.caisson.modules.treefmt`, as a
            function of the library that the configuration is evaluated
            with. It replaces the default selection, which is every
            entry named `default` followed by what the configurations
            above add.

          `extraModuleImports` (Null | (Lib -> [Module]); default `null`)

          : Modules added to the selection, whichever it is.

          `excludedDefaultModuleImports` (Null | (Lib -> [Module]); default `null`)

          : Registered modules removed from the default selection,
            matched by registry key, such as
            `lib: [ lib.caisson.modules.treefmt.<name> ]`. A module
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
            # (`lib.caisson.configs.treefmt-nix.<name>`). A configuration
            # with nothing registered under its name is refused. A
            # top configuration whose `mkLib` call passes no `name` is not
            # refused when nothing is registered for the integration,
            # and has no config module. Pass `configModule = { };` for
            # none. Further
            # modules of the class are selected with `moduleImports`,
            # from the registry.
            configModule ? null,
            # The treefmt-nix flake or source tree: a function of the
            # dependencies passed to mkLib that returns it,
            # `dependencies: dependencies.treefmt-nix`. When absent,
            # resolved from the composition's declarations under the
            # name `treefmt-nix`.
            ecosystemSrc ? null,
            # The package set the configuration runs on: a function
            # that receives the package sets available where it is
            # declared, by package config name, each for the system the
            # configuration is evaluated for, and returns the set to run on. When
            # absent, the selection of the nearest configuration above,
            # and the set named `default` where none above selects.
            defaultPkgs ? null,
            # The selection over the treefmt class of the registry. It
            # replaces the default of the class, which is every entry
            # named `default` followed by what the configurations
            # above added.
            moduleImports ? null,
            # A selection added to that selection, whichever it is.
            extraModuleImports ? null,
            # Registered modules removed from the default selection of
            # the treefmt class, matched by registry key: a function of
            # the configuration's lib,
            # `lib: [ lib.caisson.modules.treefmt.<name> ]`. Naming a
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
          [`mkConfiguration`](lib.md#lib.caisson.treefmt-nix.mkConfiguration)
          with `ecosystemArgs`, which is merged over the `evalModules`
          call last. Its `specialArgs` join the special arguments that
          caisson supplies and may not reuse their names.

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

          : The arguments of the `evalModules` call, merged over the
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
        treefmt-nix =
          let
            prevNs = (prev.caisson or { }).treefmt-nix or { };
          in
          prevNs
          // integration.namespace
          // {
            types = (prevNs.types or { }) // integration.namespace.types;
          };
      };
    };

}
