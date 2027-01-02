# SPDX-License-Identifier: MIT
#
# The structural integration: the empty integration, wrapping
# no ecosystem. Its class, `structural`, is defined by caisson itself,
# since no ecosystem owns a plain tree of configurations, and it
# carries nothing but caisson's core module: the manifest, the
# child configurations it declares, the registry selectors, and
# `caisson.exports`. Its evaluator is the module system of the composed
# library, `evalModules`. A structural configuration is the top configuration of a
# repository whose point is what it exports, and `default.nix` returns
# what `mkTopConfiguration` returns from it. It can also be a layer
# that another configuration declares under
# `caisson.children.structural`.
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

      # The evaluator's call, on the lib the configuration is evaluated with:
      # the framework modules of the class, the selection and the
      # configuration's module, with the composed library as the `lib`
      # special argument. `ecosystemArgs`, which only
      # the pattern of the `WithEcosystemArgs` variant admits, is merged over the call last.
      evaluate =
        args:
        { lib, manifest }:
        let
          selection = lib.caisson.integrations;
          registry = lib.caisson.modules.structural or { };

          # The framework module of the class.
          frameworkModules = selection.frameworkModules "structural" registry;

          moduleImports = selection.moduleImportsOf "structural" { inherit lib manifest; } args;

          # The configuration's module: the module passed, else the
          # configuration registered under the configuration's name
          # (`configs/structural/<name>`), else none for a nested
          # structural configuration, which groups the configurations
          # nested in it and may hold nothing else. A top configuration with
          # configurations registered for the integration is refused
          # where its name finds none of them, as the top configuration of
          # every other integration is.
          name = manifest.name or null;
          registered = (lib.caisson.configs or { }).structural or { };
          configModule = selection.configModuleOf {
            inherit lib name;
            integration = "structural";
            configModule = args.configModule or null;
            optional = !(selection.isCaissonTop manifest && registered != { });
          };

          moduleList =
            frameworkModules
            ++ moduleImports registry
            ++ (if configModule == null then [ ] else [ configModule ]);

          # The result of `perSystem` for each system follows the check
          # of the configuration (modules/structural/core/perSystem.nix).
          deferred = final.caisson.integrations.deferOptionCheckFollowing manifest (
            config: builtins.attrValues config.allSystems
          ) evaluation;
          evaluated = deferred.value;
          # The special arguments, and the module that refuses the
          # configuration where they name one caisson supplies.
          special = selection.ecosystemSpecialArgsOf {
            context = "caisson.structural";
          } { inherit lib; } args;
          evaluation = lib.evalModules (
            {
              class = "structural";
              specialArgs = special.value;
              modules = moduleList ++ special.modules;
            }
            // selection.ecosystemArgsBeside { } args
          );
        in
        {
          inherit (deferred)
            value
            config
            options
            graph
            confirm
            ;
          # What evalModules received: the framework module of the
          # class, the modules selected from the registry and the
          # configuration's module, or the modules that `ecosystemArgs`
          # gives in their place.
          modules = final.caisson.integrations.evaluatedModulesOf { } args moduleList;
          # The checks the configuration declares under `perSystem`, for
          # each system its children are evaluated for, as the core
          # module of the class takes them
          # (modules/structural/core/perSystem.nix).
          checkDeclarations = builtins.mapAttrs (
            _: evaluation: evaluation.caisson.checkDeclarations
          ) deferred.config.allSystems;
        };

      configuration =
        args:
        final.caisson.integrations.mkModuleConfiguration {
          selection = {
            class = "structural";
            inherit args;
          };
          type = "structural";
          # A structural configuration is no direct child: what the
          # configuration above it gives its direct children passes
          # through it (`caisson.forDirectChildren`).
          structural = true;
          defaultPkgs = args.defaultPkgs or null;
          evaluate = evaluate args;
        };

      integration = final.caisson.integrations.mkIntegration {
        name = "structural";
        class = "structural";
        # What a tool takes from a top configuration: the registries it
        # exports, the checks it gathers as `caisson.exportedChecks`
        # selects them (`checks.<system>.<name>`, which
        # `nix-build -A checks.<system>` builds), and the configurations
        # nested in it, each published in
        # `configurations.<integration>.<name>`, named from its path,
        # and in the compatibility output its integration maps it to
        # (`nixosConfigurations.<name>`). Beside them is the manifest,
        # for `manifestOf` and `topside --file`. It carries the export
        # record of what the top configuration publishes, the check record of
        # the checks it gathers, and the check category record of the
        # categories declared for those checks. A top configuration has no
        # parent to declare it under an attribute, so its name is the
        # name the composition declares on mkLib. Beside them is `lib`, the
        # composed library the configuration is evaluated with, as the
        # flake-parts integration publishes it in the `lib` output of a
        # flake.
        top =
          manifest:
          let
            exports = manifest.outputs.exports;
            published = final.caisson.integrations.publish exports.configurations;
          in
          builtins.removeAttrs exports [ "configurations" ]
          // published
          // {
            inherit (manifest.value._module.specialArgs) lib;
            checks = final.caisson.integrations.checksOutputOf {
              gathered = exports.checks;
              published = published.checks or { };
            };
            caisson.manifest = manifest // {
              exportRecord = final.caisson.integrations.recordOf exports.configurations;
              checkRecord = final.caisson.integrations.checkRecordOf manifest;
              checkCategoryRecord = final.caisson.integrations.checkCategoryRecordOf manifest;
            };
          };
        /**
          Builds a structural configuration, which groups other
          configurations or serves as a top configuration that only exports
          registry entries.

          `mkConfiguration` returns a configuration, an attribute set
          whose `type` is the integration, called with
          `{ name, parent }`. It is built with
          [`lib.caisson.mkConfiguration`](lib-caisson.md#lib.caisson.mkConfiguration).
          The parent that declares it under
          `caisson.children.structural.<name>` finalizes it, and
          `mkTopConfiguration` finalizes it in a top configuration. Nothing is
          evaluated until the manifest is forced.

          caisson evaluates these modules with `evalModules`, over the
          library that the current evaluation runs on:

          - the framework module, which is each `core` in the class and
            the caisson `core`, taken through the integration closure;
          - the selected structural modules;
          - the config module.

          When `configModule` is null, the config module is the
          configuration registered under the configuration name,
          `lib.caisson.configs.structural.<name>`. A nested structural
          configuration has no config module when nothing is registered
          under its name. A structural top configuration has no config module
          when nothing is registered for the structural integration.
          Where configurations are registered for it, a top configuration whose
          name matches none of them is refused, and the error lists them.

          The configuration manifest contains:

          - `value`, the evaluation result as `evalModules` returns it
            (`config`, `options`);
          - `outputs.exports`, which is `caisson.exports`: the
            `libOverlays`, `modules`, `pkgOverlays`, `evalDataDirs`, and
            `sourceDirs` that the selectors chose, the nested
            configurations that it exports as `configurations`, and the
            checks that `caisson.exportedChecks` selects as `checks`;
          - `children`, the child configurations.

          The integration wraps no ecosystem, so it takes no
          `ecosystemSrc`.

          # Inputs

          Takes an attribute set with these attributes:

          `configModule` (Null | Module; default `null`)

          : The top-level module of the configuration. When it is null,
            the configuration registered under the configuration name, if
            any. Further modules of the class come from `moduleImports`.

          `defaultPkgs` (Null | (AttrSet -> Pkgs); default `null`)

          : The package set that the configurations nested in this one
            run on: a function that receives the package sets available
            for each, by package config name, and returns the set to run
            on. A configuration nested in it runs on that set unless it
            or a configuration between them selects another.

          `moduleImports` (Null | (Lib -> [Module]); default `null`)

          : The selection over `lib.caisson.modules.structural`, a
            function of the library that the configuration is evaluated
            with. It replaces the class's default selection, which is
            every entry named `default` followed by what the
            configurations above added.

          `extraModuleImports` (Null | (Lib -> [Module]); default `null`)

          : A selection added to that selection, whichever it is.

          `excludedDefaultModuleImports` (Null | (Lib -> [Module]); default `null`)

          : Registered modules removed from the class's default
            selection, matched by registry key, such as
            `lib: [ lib.caisson.modules.structural.<name> ]`. Listing a
            module that the default selection does not contain is not an
            error. It removes nothing from `moduleImports`.

          `tags` (Null | [String]; default `null`)

          : The tags of the configuration, in place of its default tags.

          `extraTags` (Null | [String]; default `null`)

          : Tags added to the tags, whichever apply.

          `excludedDefaultTags` (Null | [String]; default `null`)

          : Tags removed from the default tags. It removes nothing from
            `tags`.

          # Type

          ```
          mkConfiguration ::
            {
              configModule? :: Null | Module;
              defaultPkgs? :: Null | (AttrSet -> Pkgs);
              moduleImports? :: Null | (Lib -> [Module]);
              extraModuleImports? :: Null | (Lib -> [Module]);
              excludedDefaultModuleImports? :: Null | (Lib -> [Module]);
              tags? :: Null | [String];
              extraTags? :: Null | [String];
              excludedDefaultTags? :: Null | [String];
            }
            -> Configuration
          ```

          # Examples

          ```nix
          {
            caisson.children.structural.group =
              lib.caisson.structural.mkConfiguration { };
          }
          ```
        */
        mkConfiguration =
          {
            # The configuration's module. When absent, the configuration
            # registered under the configuration's name
            # (`lib.caisson.configs.structural.<name>`), if any.
            # Further modules of the class are selected with
            # `moduleImports`, from the registry.
            configModule ? null,
            # The package set the configurations nested in this
            # configuration run on: a function that receives the package
            # sets available to each, by package config name, and returns
            # the set to run on. A configuration nested in it runs on
            # that set unless it or a configuration between them selects another.
            defaultPkgs ? null,
            # The selection over the structural class of the registry.
            # It replaces the default of the class, which is every
            # entry named `default` followed by what the
            # configurations above added.
            moduleImports ? null,
            # A selection added to that selection, whichever it is.
            extraModuleImports ? null,
            # Registered modules removed from the default selection of
            # the structural class, matched by registry key: a function
            # of the configuration's lib,
            # `lib: [ lib.caisson.modules.structural.<name> ]`. Naming a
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
          The variant of
          [`mkConfiguration`](lib.md#lib.caisson.structural.mkConfiguration)
          that also takes `ecosystemArgs`, the arguments of the
          `evalModules` call merged over the composed call last
          (`class`, `modules`). Its `specialArgs` are added to `lib`,
          the special argument that caisson supplies. A special argument
          named `lib` is refused.

          # Inputs

          Takes an attribute set with these attributes:

          `configModule` (Null | Module; default `null`)

          : As for `mkConfiguration`.

          `defaultPkgs` (Null | (AttrSet -> Pkgs); default `null`)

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

          : Merged over the composed `evalModules` call, last.

          # Type

          ```
          mkConfigurationWithEcosystemArgs ::
            {
              configModule? :: Null | Module;
              defaultPkgs? :: Null | (AttrSet -> Pkgs);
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
        structural =
          let
            prevNs = (prev.caisson or { }).structural or { };
          in
          prevNs
          // integration.namespace
          // {
            types = (prevNs.types or { }) // integration.namespace.types;
          };
      };
    };

}
