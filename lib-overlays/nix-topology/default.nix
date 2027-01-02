# SPDX-License-Identifier: MIT
#
# The nix-topology integration: it owns the `topology` class, the class of
# nix-topology's modules. A nix-topology configuration is the diagram of a
# network of computers: the NixOS configurations nested in the nix-topology configuration,
# whose `topology` options nix-topology uses, and the modules of the
# class, which add further nodes and networks. It is evaluated per
# system, for each system its parent evaluates its children for, on the package set
# selected for it.
#
# nix-topology evaluates its modules with `evalModules` over its
# `topology` directory, given the NixOS configurations to draw as the
# option `nixosConfigurations`. caisson runs that evaluation on the
# composed library, on the selected package set extended with the
# package overlay of nix-topology, and sets `nixosConfigurations` to
# the NixOS configurations that belong to the nix-topology configuration,
# evaluated for its system, each keyed by the name the nix-topology
# configuration publishes it under, relative to the nix-topology
# configuration: those it exports with no NixOS configuration between them and the
# nix-topology configuration (`lib.caisson.integrations.belongsHere`).
# Of those, the diagram takes the NixOS configurations that have the
# `topology` options, as nix-topology's flake module does. A NixOS
# configuration without caisson's NixOS module `topology` has none, and
# is not drawn. A NixOS configuration nested in a structural group of the nix-topology
# configuration is in the diagram. A NixOS configuration nested in
# another NixOS configuration is not. The default module of the class adds caisson's
# NixOS module `topology`, which imports the NixOS module of
# nix-topology, to the nearest NixOS configurations nested in the
# nix-topology configuration.
#
# The outputs are `output`, the rendered diagram, and `ecosystemSrc`,
# the nix-topology source the NixOS module `topology` imports from. An
# exported configuration is published as its evaluation result in
# `configurations.nix-topology.<name>`, and from there in
# `topology.<system>`, which takes the one exported configuration and
# refuses a second. nix-topology's flake module publishes the
# evaluation result there, so
# `nix build .#topology.<system>.config.output` builds the diagram.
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
      context = "caisson.nix-topology";

      resolveEcosystemSrc = final.caisson.integrations.resolveEcosystemSrc ecosystem;
      ecosystemAccountOf = final.caisson.integrations.ecosystemAccountOf ecosystem;
      ecosystem = {
        name = "nix-topology";
        context = "caisson.nix-topology";
        # The nix-topology flake or source tree holds the topology
        # modules, its NixOS module and its package overlay.
        holds = [
          "topology/default.nix"
          "nixos/module.nix"
          "pkgs/default.nix"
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
              "the nix-topology configuration `${name}` for ${system}"
            else
              "this nix-topology configuration for ${system}";

          pkgSets = selection.pkgSetsForSystem { inherit context what; } manifest system;
          pkgs = (selection.pkgSetOf { inherit context what; } manifest pkgSets).extend (
            import "${src}/pkgs/default.nix"
          );

          registry = lib.caisson.modules.topology or { };
          frameworkModules = selection.frameworkModules "topology" registry;
          moduleImports = selection.moduleImportsOf "topology" { inherit lib manifest; } args;

          # The configuration's module: the module passed, else the
          # configuration registered under the configuration's name
          # (`configs/nix-topology/<name>`).
          configModule = selection.configModuleOf {
            inherit lib name;
            integration = "nix-topology";
            configModule = args.configModule or null;
          };

          # The NixOS configurations that belong to this configuration,
          # evaluated for its system, as the configurations nix-topology
          # draws, by the names this configuration publishes them under,
          # relative to this configuration. They are taken
          # from the configurations this configuration exports, so its
          # `caisson.exported.nixos` selector decides which it draws. Of
          # those, it draws the ones that have the `topology` options, as
          # nix-topology's flake module does. They are taken in the
          # full evaluation; the childless evaluation takes none.
          nixosConfigurationsModule = selection.caissonModule {
            key = "caisson.topology.nixosConfigurations";
            file = "caisson-topology:nixosConfigurations";
            module =
              { config, lib, ... }:
              {
                _file = "caisson-topology:nixosConfigurations";
                nixosConfigurations =
                  if lib.caisson-core.evalManifest.childless then
                    { }
                  else
                    lib.filterAttrs (_: nixos: nixos.config ? topology) (
                      (selection.publish (
                        builtins.filter (
                          entry: entry.integration == "nixos" && entry.system == system && selection.belongsHere "nixos" entry
                        ) config.caisson.exports.configurations
                      )).configurations.nixos or { }
                    );
              };
          };

          moduleList = [
            "${src}/topology"
            nixosConfigurationsModule
          ]
          ++ frameworkModules
          ++ moduleImports registry
          ++ (if configModule == null then [ ] else [ configModule ]);

          deferred = final.caisson.integrations.deferOptionCheck manifest evaluation;
          inherit (deferred) value;
          # The special arguments, and the module that refuses the
          # configuration where they name one caisson supplies.
          special =
            selection.ecosystemSpecialArgsOf
              {
                context = "caisson.nix-topology";
              }
              {
                inherit lib pkgs;
                modulesPath = toString "${src}/topology";
              }
              args;
          evaluation = lib.evalModules (
            {
              class = "topology";
              prefix = [ "topology" ];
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
          # Where nix-topology came from, as `src` was resolved.
          ecosystems.nix-topology = ecosystemAccountOf {
            explicit = args.ecosystemSrc or null;
            inherit manifest;
          };
          # What evalModules received: the topology module tree of
          # nix-topology, recorded as a module of the nix-topology
          # source, the module that hands it the child NixOS
          # configurations, the framework module of the class, the
          # modules selected from the registry and the configuration's
          # module, or the modules that `ecosystemArgs` gives in their
          # place.
          modules = final.caisson.integrations.inEcosystem {
            name = "nix-topology";
            inherit src;
          } (selection.evaluatedModulesOf { } args moduleList);
          outputs = {
            output = value.config.output;
            ecosystemSrc = src;
          };
        };

      # A configuration is published as its evaluation result, as
      # `configurations.nix-topology.<name>`, and from there as
      # `topology.<system>`. That output holds one configuration per
      # system.
      exportsTo = {
        value = manifest: manifest.value;
        upstream = {
          attrset = "topology";
          single = true;
          bySystem = true;
        };
      };

      configuration =
        args:
        final.caisson.integrations.mkModuleConfiguration {
          selection = {
            class = "topology";
            inherit args;
          };
          type = "nix-topology";
          # A nix-topology configuration is evaluated per system: it has an
          # evaluation result for each system its parent evaluates its
          # children for.
          perSystem = true;
          defaultPkgs = args.defaultPkgs or null;
          inherit exportsTo;
          # Each evaluation result of a nix-topology configuration checks
          # that its diagram, which nix-topology renders, builds.
          checks =
            { outputs, ... }:
            {
              output = {
                derivation = outputs.output;
                category = "build";
                description = "the diagram of the nix-topology configuration, which nix-topology renders, builds";
              };
            };
          evaluate = evaluate args;
        };

      integration = final.caisson.integrations.mkIntegration {
        name = "nix-topology";
        class = "topology";
        # A nix-topology configuration that is the top configuration, as a tool uses it:
        # the evaluation result, or the evaluation results by system where the
        # composition declares several systems.
        top = final.caisson.integrations.topValue;
        /**
          Builds a nix-topology configuration, a diagram of the NixOS
          configurations nested in it, written as modules of the
          `topology` class.

          The result is a configuration, called with `{ name, parent }`.
          The configuration that declares it under
          `caisson.children.nix-topology.<name>` finalizes it, and
          `mkTopConfiguration` finalizes it in a top configuration.

          # Inputs

          Takes an attribute set with these attributes:

          `configModule` (Null | Module; default `null`)

          : The configuration's module: the diagram's nodes and
            networks, and the NixOS configurations it declares under
            `caisson.children.nixos`. When null, the configuration
            registered under its name in `configs/nix-topology`. A
            configuration with nothing registered under its name is
            refused. A top configuration whose `mkLib` call passes no `name` is
            not refused when nothing is registered for the integration,
            and has no config module. Pass `configModule = { };` for
            none.

          `ecosystemSrc` (Null | (AttrSet -> AttrSet); default `null`)

          : The nix-topology flake or source tree, as a function of the
            dependencies passed to `mkLib`, such as
            `dependencies: dependencies.nix-topology`. When null, it is
            resolved from the composition under the name
            `nix-topology`.

          `defaultPkgs` (Null | (AttrSet -> AttrSet); default `null`)

          : The package set selection for the configuration: a function
            that receives the package sets available where it is
            declared, by package config name, each for the system the
            configuration is evaluated for, and returns the set to run
            on. When null, the selection of the nearest configuration
            above applies, and the package set named `default` where
            none above selects.

          `moduleImports` (Null | (Lib -> [Module]); default `null`)

          : The selection from `lib.caisson.modules.topology`, as a
            function of the library that the configuration is evaluated
            with. It replaces the default selection, which is every
            entry named `default` followed by what the configurations
            above add.

          `extraModuleImports` (Null | (Lib -> [Module]); default `null`)

          : Modules added to the selection, whichever it is.

          `excludedDefaultModuleImports` (Null | (Lib -> [Module]); default `null`)

          : Registered modules removed from the default selection,
            matched by registry key, such as
            `lib: [ lib.caisson.modules.topology.<name> ]`. A module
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
            # The configuration's module: the nodes and networks of the
            # diagram, and the NixOS configurations it declares under
            # `caisson.children.nixos`. When absent, the
            # configuration registered under the configuration's name
            # (`lib.caisson.configs.nix-topology.<name>`). A configuration
            # with nothing registered under its name is refused. A
            # top configuration whose `mkLib` call passes no `name` is not
            # refused when nothing is registered for the integration,
            # and has no config module. Pass `configModule = { };` for
            # none. Further
            # modules of the class are selected with `moduleImports`,
            # from the registry.
            configModule ? null,
            # The nix-topology flake or source tree: a function of the
            # dependencies passed to mkLib that returns it,
            # `dependencies: dependencies.nix-topology`. When absent,
            # resolved from the composition's declarations under the
            # name `nix-topology`.
            ecosystemSrc ? null,
            # The package set the configuration runs on: a function
            # that receives the package sets available where it is
            # declared, by package config name, each for the system the
            # configuration is evaluated for, and returns the set to run on. When
            # absent, the selection of the nearest configuration above,
            # and the set named `default` where none above selects.
            defaultPkgs ? null,
            # The selection over the topology class of the registry. It
            # replaces the default of the class, which is every entry
            # named `default` followed by what the configurations
            # above added.
            moduleImports ? null,
            # A selection added to that selection, whichever it is.
            extraModuleImports ? null,
            # Registered modules removed from the default selection of
            # the topology class, matched by registry key: a function of
            # the configuration's lib,
            # `lib: [ lib.caisson.modules.topology.<name> ]`. Naming a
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
          [`mkConfiguration`](lib.md#lib.caisson.nix-topology.mkConfiguration)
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
        nix-topology =
          let
            prevNs = (prev.caisson or { }).nix-topology or { };
          in
          prevNs
          // integration.namespace
          // {
            types = (prevNs.types or { }) // integration.namespace.types;
          };
      };
    };

}
