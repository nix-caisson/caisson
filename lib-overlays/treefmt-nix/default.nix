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
# its `submoduleWith` returns, so caisson reads them from that type.
#
# The outputs are what treefmt-nix builds: `wrapper`, treefmt with its
# configuration, which `nix fmt` runs; `configFile`, the `treefmt.toml`;
# `programs`, the formatters by name; and `check`, the function that
# takes a source tree and builds a derivation that fails when the tree
# is not formatted. An exported configuration is published as its
# wrapper in `configurations.treefmt-nix.<name>`, and from there in
# `formatter.<system>`, which `nix fmt` reads. That output takes the
# one exported configuration and refuses a second. In a caisson top
# that knows its root (`mkLib`'s `root`), the configuration declared
# under the name `formatter` also has the output `rootCheck`, its
# check over that root, which is
# its default check `treefmt`, of the category `format`. The caisson
# top gathers that check into its `checks`, which `nix flake check`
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
      context = "lib.caisson.treefmt-nix.mkConfiguration";

      resolveEcosystemSrc = final.caisson.integrations.resolveEcosystemSrc ecosystem;
      ecosystemAccountOf = final.caisson.integrations.ecosystemAccountOf ecosystem;
      ecosystem = {
        name = "treefmt-nix";
        context = "caisson.treefmt-nix";
        # The treefmt-nix flake or source tree, whose `default.nix` is
        # its library, which reads the options of `module-options.nix`.
        holds = [
          "default.nix"
          "module-options.nix"
        ];
      };

      # The library of a treefmt-nix source, which builds the module
      # evaluation from `submodule-modules` and `submoduleWith`.
      libraryOf =
        ecosystemSrc:
        let
          library = import (if builtins.isAttrs ecosystemSrc then ecosystemSrc.outPath else ecosystemSrc);
        in
        if library ? submodule-modules && library ? submoduleWith then
          library
        else
          throw "${context} requires `ecosystemSrc` to be a treefmt-nix flake or source tree (whose default.nix has submodule-modules and submoduleWith).";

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
            context = "lib.caisson.treefmt-nix.mkConfigurationWithEcosystemArgs";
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
          # the modules of the composition.
          modules = [
            (final.caisson.integrations.ecosystemUnit {
              key = "treefmt-nix";
              project = "treefmt-nix";
              file = null;
            })
          ]
          ++ moduleList;
          outputs = {
            inherit (build)
              wrapper
              configFile
              programs
              check
              ;
            # The check over the source tree of the caisson top, for the
            # configuration named `formatter` in a caisson top that
            # knows its root; null for any other configuration.
            rootCheck =
              if name == "formatter" && (manifest.root or null) != null then build.check manifest.root else null;
          };
        };

      # A configuration is published as its wrapper, which `nix fmt`
      # reads from `formatter.<system>`. That output holds one
      # configuration per system.
      exportsTo = {
        value = manifest: manifest.outputs.wrapper;
        upstream = {
          attrset = "formatter";
          single = true;
          bySystem = true;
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
          # The configuration that has a check over the source tree of
          # the caisson top checks that the tree is formatted, so
          # `nix flake check` fails when it is not. Whether it has the
          # check is read from its name and the root, as `rootCheck` is,
          # so a configuration `formatter` whose package set or source
          # fails fails the derivation of its check `treefmt` alone.
          checks =
            {
              outputs,
              name,
              root,
              ...
            }:
            if name != "formatter" || root == null then
              { }
            else
              {
                treefmt = {
                  derivation = outputs.rootCheck;
                  category = "format";
                  description = "the source tree of the caisson top is formatted as the treefmt-nix configuration `formatter` formats it";
                };
              };
          evaluate = evaluate args;
        };

      integration = final.caisson.integrations.mkIntegration {
        name = "treefmt-nix";
        class = "treefmt";
        # A treefmt-nix configuration that is a caisson top, as a tool reads it: the
        # evaluation result, or the evaluation results by system where
        # the composition declares several systems.
        top = final.caisson.integrations.topValue;
        # What these return is a configuration, an attribute set that holds
        # the integration as `type` and is called as a function of
        # `{ name, parent }` through `__functor`: a parent that declares it under
        # `caisson.children.treefmt-nix.<name>` finalizes it, and
        # `mkTopConfiguration` finalizes it at a caisson top.
        mkConfiguration =
          {
            # The configuration's module. When absent, the configuration
            # registered under the configuration's name
            # (`lib.caisson.configs.treefmt-nix.<name>`), if any. Further
            # modules of the class are selected with `moduleImports`,
            # from the registry.
            configModule ? null,
            # The treefmt-nix flake or source tree; resolved from the
            # composition's declarations under the name `treefmt-nix`
            # when absent.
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
          }@args:
          configuration args;
        # The same arguments and `ecosystemArgs`, the evaluator's
        # arguments merged over the composed call last. Its
        # `specialArgs` join the special arguments caisson supplies,
        # which it may not name.
        mkConfigurationWithEcosystemArgs =
          {
            configModule ? null,
            ecosystemSrc ? null,
            defaultPkgs ? null,
            moduleImports ? null,
            extraModuleImports ? null,
            ecosystemArgs ? null,
          }@args:
          configuration args;
      };
    in
    {
      caisson = (prev.caisson or { }) // {
        treefmt-nix = integration.namespace;
      };
    };

}
