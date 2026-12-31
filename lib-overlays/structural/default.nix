# SPDX-License-Identifier: MIT
#
# The structural integration: the empty integration, wrapping
# no ecosystem. Its class, `structural`, is defined by caisson itself,
# since no ecosystem owns a plain tree of configurations, and it
# carries nothing but caisson's core module: the manifest, the
# child configurations it declares, the registry selectors, and
# `caisson.exports`. Its evaluator is the module system of the composed
# library, `evalModules`. A structural configuration is the caisson top of a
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
          # nested in it and may hold nothing else. A caisson top with
          # configurations registered for the integration is refused
          # where its name finds none of them, as the caisson top of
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
            context = "lib.caisson.structural.mkConfigurationWithEcosystemArgs";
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
          # configuration's module.
          modules = moduleList;
          # The checks the configuration declares under `perSystem`, for
          # each system its children are evaluated for, as the core
          # module of the class reads them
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
        # What a tool reads from a caisson top: the registries it
        # exports, the checks it gathers as `caisson.exportedChecks`
        # selects them (`checks.<system>.<name>`, which
        # `nix-build -A checks.<system>` builds), and the configurations
        # nested in it, each published in
        # `configurations.<integration>.<name>`, named from its path,
        # and in the compatibility output its integration maps it to
        # (`nixosConfigurations.<name>`). Beside them is the manifest,
        # for `manifestOf` and `topside --file`. It carries the export
        # record of what the caisson top publishes, the check record of
        # the checks it gathers, and the check category record of the
        # categories declared for those checks. A caisson top has no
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
        # What these return is a configuration, an attribute set that holds
        # the integration as `type` and is called as a function of
        # `{ name, parent }` through `__functor`: the parent that declares it under
        # `caisson.children.structural.<name>` finalizes it, and
        # `mkTopConfiguration` finalizes it at a caisson top. The integration
        # wraps no ecosystem, so there is no `ecosystemSrc` here.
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
        # The same arguments and `ecosystemArgs`, the evaluator's
        # arguments merged over the composed call last. Its
        # `specialArgs` join the special argument caisson supplies,
        # `lib`, which it may not name.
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
