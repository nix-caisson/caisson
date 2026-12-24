# SPDX-License-Identifier: MIT
#
# The structural integration: the empty integration, wrapping
# no ecosystem. Its class, `structural`, is defined by caisson itself,
# since no ecosystem owns a plain tree of configurations, and it
# carries nothing but caisson's core module: the manifest, the
# configurations declared inside it, the registry selectors and
# `caisson.exports`. Its evaluator is the module system of the composed
# library, `evalModules`. A structural configuration is the caisson top of a
# repository whose point is what it exports, and `default.nix` returns
# what `mkTopConfiguration` returns from it. It can also be a layer
# declared inside another configuration under
# `caisson.structural.configurations`.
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
      # configuration's module, with the composition's dependencies
      # as the `inputs` special argument. `ecosystemArgs`, which only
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
          # (`configs/structural/<name>`), else none.
          name = manifest.name or null;
          configModule = selection.configModuleOf {
            inherit lib name;
            integration = "structural";
            configModule = args.configModule or null;
          };

          moduleList =
            frameworkModules
            ++ moduleImports registry
            ++ (if configModule == null then [ ] else [ configModule ]);

          evaluated = lib.evalModules (
            {
              class = "structural";
              specialArgs = {
                inherit lib;
                inputs = manifest.dependencies;
              }
              // (if (args.pkgSets or null) != null then { inherit (args) pkgSets; } else { })
              // (if (args.specialArgs or null) != null then args.specialArgs else { });
              modules = moduleList;
            }
            // (if (args.ecosystemArgs or null) != null then args.ecosystemArgs else { })
          );
        in
        {
          value = evaluated;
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
          ) evaluated.config.allSystems;
        };

      configuration =
        args:
        final.caisson.integrations.mkModuleConfiguration {
          selection = {
            class = "structural";
            inherit args;
          };
          type = "structural";
          defaultPkgs = args.defaultPkgs or null;
          evaluate = evaluate args;
        };

      integration = final.caisson.integrations.mkIntegration {
        name = "structural";
        class = "structural";
        # What a tool reads from a caisson top: the registries it
        # exports, the checks it gathers as `caisson.exportedChecks`
        # selects them (`checks.<system>.<name>`, which
        # `nix-build -A checks` builds), and the configurations declared
        # inside it, each published under the output attribute set its
        # integration declares and named from its path
        # (`nixosConfigurations.<name>`), with the manifest beside them
        # for `manifestOf` and `topside --file`, carrying the export
        # record of what the caisson top publishes and the check record
        # of the checks it gathers. A caisson top has no parent to
        # declare it under an attribute, so its name is the name the
        # composition declares on mkLib. Beside them is `lib`, the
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
            };
          };
        # What these return is a configuration, a function of
        # `{ name, parent }`: the parent that declares it under
        # `caisson.structural.configurations.<name>` finalizes it, and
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
            # The package sets, handed to the modules as the `pkgSets`
            # special argument.
            pkgSets ? null,
            # The package set the configurations declared inside this
            # configuration run on: a function that receives the package
            # sets available to each, by package config name, and returns
            # the set to run on. A configuration declared inside runs on
            # it unless it or a configuration between them selects another.
            defaultPkgs ? null,
            # The selection over the structural class of the registry.
            # It replaces the default of the class, which is every
            # entry named `default` followed by what the
            # configurations above added.
            moduleImports ? null,
            # A selection added to that selection, whichever it is.
            extraModuleImports ? null,
            # Extra module arguments, merged over those the framework
            # supplies.
            specialArgs ? null,
          }@args:
          configuration args;
        # The same arguments and `ecosystemArgs`, the evaluator's
        # arguments merged over the composed call last.
        mkConfigurationWithEcosystemArgs =
          {
            configModule ? null,
            pkgSets ? null,
            defaultPkgs ? null,
            moduleImports ? null,
            extraModuleImports ? null,
            specialArgs ? null,
            ecosystemArgs ? null,
          }@args:
          configuration args;
      };

    in
    {
      caisson = (prev.caisson or { }) // {
        structural = integration.namespace;
      };
    };

}
