# SPDX-License-Identifier: MIT
#
# The kubenix integration: it owns the `kubenix` class, the class of
# kubenix's modules. A kubenix configuration is a set of Kubernetes
# resources written as kubenix modules, which import the kubenix modules
# they use from the `kubenix` argument (`kubenix.modules.k8s`). It is
# evaluated per system, once for each system its parent evaluates its children for, on the
# package set selected for it.
#
# kubenix evaluates its modules with its `evalModules`: `evalModules` on
# the library of the package set extended with kubenix's
# `upstreamables.nix`, with the special argument `kubenix` holding its
# library, its `evalModules` and its modules. caisson makes that
# evaluation on the composed library extended the same way.
#
# The output is `result`, the resources as a JSON file, which
# `kubectl apply -f` reads; it is the `kubernetes.result` of kubenix's
# `k8s` module, so a configuration that imports that module has it. A
# configuration is published as `configurations.kubenix.<name>`, the
# evaluation result, whose `config.kubernetes.result` is the result.
# kubenix defines no flake output, so caisson publishes the
# configuration under no other output attribute set.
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
      context = "caisson.kubenix";

      resolveEcosystemSrc = final.caisson.integrations.resolveEcosystemSrc ecosystem;
      ecosystemAccountOf = final.caisson.integrations.ecosystemAccountOf ecosystem;
      ecosystem = {
        name = "kubenix";
        context = "caisson.kubenix";
        # The kubenix flake or source tree holds its library at `lib`
        # and its modules at `modules`.
        holds = [
          "lib/default.nix"
          "lib/upstreamables.nix"
          "lib/eval-modules.nix"
          "modules/default.nix"
        ];
      };

      evaluate =
        args:
        { lib, manifest }:
        let
          selection = lib.caisson.integrations;
          src = resolveEcosystemSrc {
            explicit = args.ecosystemSrc or null;
            inherit manifest;
          };

          name = manifest.name or null;
          inherit (manifest) system;
          what =
            if name != null then
              "the kubenix configuration `${name}` for ${system}"
            else
              "this kubenix configuration for ${system}";

          pkgSets = selection.pkgSetsForSystem { inherit context what; } manifest system;
          pkgs = selection.pkgSetOf { inherit context what; } manifest pkgSets;

          # The composed library extended with kubenix's
          # `upstreamables.nix`, as kubenix extends the library of the
          # package set. `extend` extends the library of nixpkgs, so the
          # composed library is laid over it again, with the module
          # system of the extension.
          kubenixLib = lib.extend (
            self: super:
            lib
            // {
              inherit (super) modules types evalModules;
            }
            // import "${src}/lib/upstreamables.nix" {
              lib = self;
              inherit pkgs;
            }
          );

          registry = lib.caisson.modules.kubenix or { };
          frameworkModules = selection.frameworkModules "kubenix" registry;
          moduleImports = selection.moduleImportsOf "kubenix" { inherit lib manifest; } args;

          # The configuration's module: the module passed, else the
          # configuration registered under the configuration's name
          # (`configs/kubenix/<name>`).
          configModule = selection.configModuleOf {
            inherit lib name;
            integration = "kubenix";
            configModule = args.configModule or null;
          };

          moduleList =
            frameworkModules
            ++ moduleImports registry
            ++ (if configModule == null then [ ] else [ configModule ])
            ++ [
              (selection.caissonModule {
                key = "caisson.kubenix.pkgSet";
                file = "caisson-kubenix:args";
                module = {
                  _file = "caisson-kubenix:args";
                  config._module.args = {
                    inherit pkgs;
                    name = "default";
                  };
                };
              })
            ];

          deferred = final.caisson.integrations.deferOptionCheck manifest evaluation;
          inherit (deferred) value;
          # The special arguments, and the module that refuses the
          # configuration where they name one caisson supplies.
          special =
            selection.ecosystemSpecialArgsOf
              {
                inherit context;
              }
              {
                inherit pkgs;
                lib = kubenixLib;
                kubenix = {
                  lib = import "${src}/lib" {
                    inherit pkgs;
                    inherit (pkgs) lib;
                  };
                  evalModules = import "${src}/lib/eval-modules.nix" { inherit pkgs; };
                  modules = import "${src}/modules";
                };
              }
              args;
          evaluation = kubenixLib.evalModules (
            {
              class = "kubenix";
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
          # Where kubenix came from, as `src` was resolved.
          ecosystems.kubenix = ecosystemAccountOf {
            explicit = args.ecosystemSrc or null;
            inherit manifest;
          };
          # What evalModules received: the framework module of the
          # class, the modules selected from the registry, the
          # configuration's module and the module that hands the
          # modules their arguments. The modules of kubenix reach the
          # configuration's module through the `kubenix` special
          # argument, imported only where a module selects them, so
          # none of kubenix's modules are declared here. `ecosystemArgs`
          # can give other modules in their place.
          modules = final.caisson.integrations.evaluatedModulesOf { } args moduleList;
          outputs.result =
            value.config.kubernetes.result
              or (throw "${context}: ${what} has no `kubernetes.result`; it imports kubenix's `k8s` module from `kubenix.modules.k8s` to have one.");
        };

      # A kubenix configuration is published as
      # `configurations.kubenix.<name>`, the evaluation result kubenix's
      # `evalModules` returns, whose `config.kubernetes.result` is its
      # result.
      exportsTo = {
        value = manifest: manifest.value;
      };

      configuration =
        args:
        final.caisson.integrations.mkModuleConfiguration {
          selection = {
            class = "kubenix";
            inherit args;
          };
          type = "kubenix";
          # A kubenix configuration is evaluated per system: it has an
          # evaluation result for each system its parent evaluates its
          # children for.
          perSystem = true;
          defaultPkgs = args.defaultPkgs or null;
          inherit exportsTo;
          # Each evaluation result of a kubenix configuration checks that
          # its resources, the JSON file `kubectl apply -f` reads, build.
          # A configuration without kubenix's `k8s` module has no such
          # file, and its check fails with the message of
          # `outputs.result`.
          checks =
            { outputs, ... }:
            {
              result = {
                derivation = outputs.result;
                category = "build";
                description = "the resources of the kubenix configuration, as the JSON file `kubectl apply -f` reads, build";
              };
            };
          evaluate = evaluate args;
        };

      integration = final.caisson.integrations.mkIntegration {
        name = "kubenix";
        class = "kubenix";
        # A kubenix configuration that is the top configuration, as a tool uses it: the
        # evaluation result, or the evaluation results by system where
        # the composition declares several systems.
        top = final.caisson.integrations.topValue;
        /**
          Builds a kubenix configuration, Kubernetes resources written
          as modules of the `kubenix` class.

          The result is a configuration, called with `{ name, parent }`.
          The configuration that declares it under
          `caisson.children.kubenix.<name>` finalizes it, and
          `mkTopConfiguration` finalizes it in a top configuration.

          # Inputs

          Takes an attribute set with these attributes:

          `configModule` (Null | Module; default `null`)

          : The configuration's module. When null, the configuration
            registered under its name in `configs/kubenix`. A
            configuration with nothing registered under its name is
            refused. A top configuration whose `mkLib` call passes no `name` is
            not refused when nothing is registered for the integration,
            and has no config module. Pass `configModule = { };` for
            none.

          `ecosystemSrc` (Null | (AttrSet -> AttrSet); default `null`)

          : The kubenix flake or source tree, as a function of the
            dependencies passed to `mkLib`, such as
            `dependencies: dependencies.kubenix`. When null, it is
            resolved from the composition under the name `kubenix`.

          `defaultPkgs` (Null | (AttrSet -> AttrSet); default `null`)

          : The package set selection for the configuration: a function
            that receives the package sets available where it is
            declared, by package config name, each for the system the
            configuration is evaluated for, and returns the set to run
            on. When null, the selection of the nearest configuration
            above applies, and the package set named `default` where
            none above selects.

          `moduleImports` (Null | (Lib -> [Module]); default `null`)

          : The selection from `lib.caisson.modules.kubenix`, as a
            function of the library that the configuration is evaluated
            with. It replaces the default selection, which is every
            entry named `default` followed by what the configurations
            above add.

          `extraModuleImports` (Null | (Lib -> [Module]); default `null`)

          : Modules added to the selection, whichever it is.

          `excludedDefaultModuleImports` (Null | (Lib -> [Module]); default `null`)

          : Registered modules removed from the default selection,
            matched by registry key, such as
            `lib: [ lib.caisson.modules.kubenix.<name> ]`. A module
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
            # (`lib.caisson.configs.kubenix.<name>`). A configuration
            # with nothing registered under its name is refused. A
            # top configuration whose `mkLib` call passes no `name` is not
            # refused when nothing is registered for the integration,
            # and has no config module. Pass `configModule = { };` for
            # none. Further
            # modules of the class are selected with `moduleImports`,
            # from the registry.
            configModule ? null,
            # The kubenix flake or source tree: a function of the
            # dependencies passed to mkLib that returns it,
            # `dependencies: dependencies.kubenix`. When absent,
            # resolved from the composition's declarations.
            ecosystemSrc ? null,
            # The package set the configuration runs on: a function
            # that receives the package sets available where it is
            # declared, by package config name, each for the system the
            # configuration is evaluated for, and returns the set to run on. When
            # absent, the selection of the nearest configuration above,
            # and the set named `default` where none above selects.
            defaultPkgs ? null,
            # The selection over the kubenix class of the registry. It
            # replaces the default of the class, which is every entry
            # named `default` followed by what the configurations
            # above added.
            moduleImports ? null,
            # A selection added to that selection, whichever it is.
            extraModuleImports ? null,
            # Registered modules removed from the default selection of
            # the kubenix class, matched by registry key: a function of
            # the configuration's lib,
            # `lib: [ lib.caisson.modules.kubenix.<name> ]`. Naming a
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
          [`mkConfiguration`](lib.md#lib.caisson.kubenix.mkConfiguration)
          with `ecosystemArgs`, which is merged over the evaluator call
          last. Its `specialArgs` join the special arguments that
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

          : The arguments of the evaluator call, merged over the call
            that caisson composes.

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
        kubenix =
          let
            prevNs = (prev.caisson or { }).kubenix or { };
          in
          prevNs
          // integration.namespace
          // {
            types = (prevNs.types or { }) // integration.namespace.types;
          };
      };
    };

}
