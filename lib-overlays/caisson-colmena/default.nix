# SPDX-License-Identifier: MIT
#
# The caisson-colmena integration, the native colmena integration: it
# owns the `caisson-colmena` class, prefixed because caisson defines
# it, colmena's hive format being no module class. A colmena
# configuration is a module of that class with
# `meta`, the metadata colmena's command reads. It declares the NixOS
# configurations colmena deploys the way any configuration declares
# NixOS configurations, under `caisson.children.nixos.<name>`.
#
# The nodes are the NixOS configurations nested in the colmena
# configuration that are exported to it, each under the name it is
# published under.
# The default module of the class adds caisson's `colmena-deployment`
# NixOS module to those configurations, which declares colmena's
# `deployment` options; the integration reads `deployment` back from
# each node and builds the hive: the small versioned attribute set
# (the hive schema) that colmena's command reads. Every node is an
# evaluated NixOS configuration, so settings written for colmena's
# `makeHive`, such as `defaults` and `meta.nixpkgs`, do not apply here.
#
# A colmena configuration is published as
# `configurations.<integration>.<name>`, and from there as
# `colmenaHive`, an output that holds a single value, so a caisson top
# publishes one colmena configuration. The nodes are published as well, as the NixOS
# configurations they are, so `nixos-rebuild` and `colmena apply` build
# the same system.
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

      # The name of the integration a colmena configuration was built
      # with, from its manifest, for the messages: this integration, or
      # the `colmena` integration, which builds on it.
      contextOf = manifest: "lib.caisson.${manifest.type or "caisson-colmena"}";
      # The colmena source of a configuration and its account, from its
      # manifest, with the messages naming the integration the
      # configuration was built with.
      resolveEcosystemSrc =
        args:
        final.caisson.integrations.resolveEcosystemSrc (
          ecosystem // { context = contextOf args.manifest; }
        ) args;
      ecosystemAccountOf =
        args:
        final.caisson.integrations.ecosystemAccountOf (
          ecosystem // { context = contextOf args.manifest; }
        ) args;
      ecosystem = {
        name = "colmena";
        # A colmena flake publishes the hive schema as `lib.makeHive`
        # and the node modules under `nixosModules`. They are the
        # `deployment` options and the modules that act on them.
        # caisson's `colmena-deployment` NixOS module imports them into
        # the nodes of a caisson-colmena configuration, and the colmena
        # integration imports them into its nodes.
        holds = [ ];
        publishes = [
          [
            "lib"
            "makeHive"
          ]
        ]
        ++
          builtins.map
            (module: [
              "nixosModules"
              module
            ])
            [
              "deploymentOptions"
              "assertionModule"
              "keyChownModule"
              "keyServiceModule"
            ];
      };

      # The hive schema this integration emits. Colmena's command asserts
      # the version; the evaluator step asserts it against the makeHive
      # of the ecosystem source, so a colmena revision that moves the
      # schema fails loudly at evaluation rather than at deploy time.
      schema = "v0.5";
      metaConfigKeys = [
        "name"
        "description"
        "machinesFile"
        "allowApplyAll"
      ];

      # The options of the class. `meta` declares the keys colmena's
      # command reads (its metaOptions also declare per-node package
      # sets and special arguments, which have no meaning here: every
      # node is an evaluated configuration already).
      colmenaOptions =
        { lib, ... }:
        {
          options.meta = {
            name = lib.mkOption {
              type = lib.types.str;
              default = "hive";
              description = "The name colmena's command shows for this configuration.";
            };
            description = lib.mkOption {
              type = lib.types.str;
              default = "A Colmena Hive";
              description = "A short description of the configuration.";
            };
            machinesFile = lib.mkOption {
              type = lib.types.nullOr lib.types.path;
              default = null;
              apply = value: if value == null then null else toString value;
              description = "The machines file passed to nix-store as `builders` when realizing the nodes.";
            };
            allowApplyAll = lib.mkOption {
              type = lib.types.bool;
              default = true;
              description = "Whether `colmena apply` without a node filter is allowed.";
            };
          };
        };

      # colmena's command selects nodes with a filter whose grammar
      # reserves characters: a leading `@` names a tag and a `,`
      # separates entries. A node whose name uses either, or is empty,
      # could never be addressed, so the hive refuses it.
      unaddressable = name: name == "" || final.hasPrefix "@" name || final.hasInfix "," name;

      # A node colmena deploys is a single evaluation result of a NixOS
      # configuration. A NixOS configuration whose parent evaluates its
      # children for several systems is evaluated per system, and
      # publishing would make each evaluation result a node. The NixOS
      # configurations evaluated more than once, each with its name and
      # its systems: the NixOS entries grouped by their path without the
      # system segments, where a group has more than one entry.
      evaluatedMoreThanOnce =
        entries:
        let
          nixosEntries = builtins.filter (entry: entry.integration == "nixos") entries;
          nameOf =
            entry:
            final.caisson.integrations.displayName (
              builtins.map (segment: segment.name) (
                builtins.filter (segment: segment.type != "system") entry.path
              )
            );
          grouped = builtins.groupBy nameOf nixosEntries;
        in
        final.mapAttrsToList (name: group: {
          inherit name;
          systems = builtins.map (entry: entry.system) group;
        }) (final.filterAttrs (_: group: builtins.length group > 1) grouped);

      # The nodes, by the name each is published under: the NixOS
      # configurations among the entries the colmena configuration
      # exports that belong to it (`integrations.belongsHere`), those
      # with no NixOS configuration between them and the colmena
      # configuration. A NixOS configuration nested in a disk layout or
      # a structural group is a node. A NixOS configuration that a node
      # declares, such as an image, belongs to the node and is not a node. A node is
      # refused when it has more than one evaluation result, when colmena could
      # not select it, and when it does not declare the `deployment`
      # options colmena reads.
      nodesOf =
        context: allEntries:
        let
          entries = builtins.filter (
            entry: entry.integration == "nixos" && final.caisson.integrations.belongsHere "nixos" entry
          ) allEntries;
          repeated = evaluatedMoreThanOnce entries;
          published = (final.caisson.integrations.publish entries).configurations.nixos or { };
          bad = builtins.filter unaddressable (builtins.attrNames published);
          checked =
            name: node:
            if node ? config && node.config ? deployment then
              node
            else
              throw ''
                ${context}: the node `${name}` declares no `deployment` options,
                which colmena reads. A NixOS configuration nested in a colmena
                configuration gets them from caisson's `colmena-deployment` module by
                default; a configuration that passes `moduleImports` lists that module itself.
              '';
        in
        if repeated != [ ] then
          throw ''
            ${context}: a node is a single evaluation result of a NixOS configuration,
            and these NixOS configurations are evaluated per system, for more than one system:
            ${builtins.concatStringsSep "\n" (
              builtins.map (
                nixos: "  `${nixos.name}`, for ${builtins.concatStringsSep ", " nixos.systems}"
              ) repeated
            )}
            Nest each NixOS configuration in a configuration that evaluates its children for a single system.
          ''
        else if bad == [ ] then
          builtins.mapAttrs checked published
        else
          throw ''
            ${context}: colmena's node filter cannot address ${
              builtins.concatStringsSep ", " (map (n: "\"${n}\"") bad)
            }. A node name is non-empty, does not start with `@` (a tag) and contains no `,` (a separator).
          '';

      # The package set `colmena eval` hands the expression it
      # evaluates as `pkgs`: the set the package set selection that
      # applies to the colmena configuration picks, for the system of
      # the colmena configuration: the `system` it is constructed with.
      # A colmena configuration constructed without one takes the
      # system of the evaluating machine, `builtins.currentSystem`,
      # which `colmena eval --impure` provides.
      # `manifest` is the manifest of the colmena configuration.
      introspectPkgsOf =
        manifest:
        let
          context = contextOf manifest;
          system =
            manifest.system or builtins.currentSystem or (throw ''
              ${context}: `colmena eval` reads the package set of the colmena
              configuration for the system evaluating it, since the colmena configuration
              states no `system`, and pure evaluation has no current system.
              Construct the colmena configuration with `system`, or run `colmena eval --impure`.
            '');
          messages = {
            inherit context;
            what = "`colmena eval` of the colmena configuration for ${system}";
          };
          pkgSets = final.caisson.integrations.pkgSetsForSystem messages manifest system;
        in
        final.caisson.integrations.pkgSetOf messages manifest pkgSets;

      # The hive: the attributes colmena's command reads, under the
      # schema version it asserts. The deployment settings of a node are
      # its `deployment` options as its configuration defines them, with
      # the target host that caisson's `colmena-deployment` module
      # defaults (modules/nixos/colmena-deployment). `pkgs` is the
      # package set `colmena eval` hands its expression, read only by
      # `introspect`. `context` names the integration the colmena
      # configuration was built with, in the messages.
      hiveOf =
        {
          context,
          src,
          config,
          pkgs,
        }:
        let
          nodes = nodesOf context config.caisson.exports.configurations;
          upstreamSchema = (src.lib.makeHive { }).__schema;
        in
        if upstreamSchema != schema then
          throw "${context} emits hive schema ${schema}, but this colmena expects ${upstreamSchema}."
        else
          rec {
            __schema = schema;
            inherit nodes;
            toplevel = builtins.mapAttrs (_: node: node.config.system.build.toplevel) nodes;
            deploymentConfig = builtins.mapAttrs (_: node: node.config.deployment) nodes;
            deploymentConfigSelected =
              names: final.filterAttrs (name: _: builtins.elem name names) deploymentConfig;
            evalSelected = names: final.filterAttrs (name: _: builtins.elem name names) toplevel;
            evalSelectedDrvPaths = names: builtins.mapAttrs (_: drv: drv.drvPath) (evalSelected names);
            metaConfig = final.getAttrs metaConfigKeys config.meta;
            introspect =
              f:
              f {
                lib = final;
                inherit pkgs nodes;
              };
          };

      # The evaluator's call, on the lib the configuration is evaluated with:
      # the options of the class, the framework modules of the class, the
      # selection and the configuration's module, with the composed
      # library as the `lib` special argument. `ecosystemArgs`, which
      # only the pattern of the `WithEcosystemArgs` variant admits, is
      # merged over the call last.
      evaluate =
        args:
        { lib, manifest }:
        let
          selection = lib.caisson.integrations;
          src = resolveEcosystemSrc {
            explicit = args.ecosystemSrc or null;
            inherit manifest;
          };
          registry = lib.caisson.modules.caisson-colmena or { };
          frameworkModules = selection.frameworkModules "caisson-colmena" registry;
          moduleImports = selection.moduleImportsOf "caisson-colmena" { inherit lib manifest; } args;

          # The configuration's module: the module passed, else the
          # configuration registered under the configuration's name
          # (`configs/caisson-colmena/<name>`).
          name = manifest.name or null;
          configModule = selection.configModuleOf {
            inherit lib name;
            integration = "caisson-colmena";
            configModule = args.configModule or null;
          };

          moduleList = [
            (selection.caissonModule {
              key = "caisson.caisson-colmena.colmenaOptions";
              file = "caisson-caisson-colmena:colmenaOptions";
              module = colmenaOptions;
            })
          ]
          ++ frameworkModules
          ++ moduleImports registry
          ++ (if configModule == null then [ ] else [ configModule ]);

          deferred = final.caisson.integrations.deferOptionCheck manifest evaluation;
          evaluated = deferred.value;
          # The special arguments, and the module that refuses the
          # configuration where they name one caisson supplies.
          special = selection.ecosystemSpecialArgsOf {
            context = "lib.caisson.caisson-colmena.mkConfigurationWithEcosystemArgs";
          } { inherit lib; } args;
          evaluation = lib.evalModules (
            {
              class = "caisson-colmena";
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
          # Where colmena came from, as `src` was resolved.
          ecosystems.colmena = ecosystemAccountOf {
            explicit = args.ecosystemSrc or null;
            inherit manifest;
          };
          # What evalModules received: the options of the class, the
          # framework module of the class, the modules selected from
          # the registry and the configuration's module. Each node is a
          # separate NixOS configuration, and the history of the node
          # records the modules NixOS received.
          modules = moduleList;
          # The hive, and the colmena source that the nodes'
          # `colmena-deployment` NixOS module imports colmena's modules
          # from.
          outputs = {
            hive = hiveOf {
              context = contextOf manifest;
              inherit src;
              inherit (evaluated) config;
              pkgs = introspectPkgsOf manifest;
            };
            ecosystemSrc = src;
          };
        };

      # A colmena configuration is published as its hive, under
      # `configurations.<integration>.<name>`, and from there as
      # `colmenaHive`, an output that holds a single value.
      exportsTo = {
        value = manifest: manifest.outputs.hive;
        upstream = {
          attrset = "colmenaHive";
          single = true;
        };
      };

      configuration =
        args:
        final.caisson.integrations.mkModuleConfiguration {
          selection = {
            class = "caisson-colmena";
            inherit args;
          };
          type = "caisson-colmena";
          system = args.system or null;
          defaultPkgs = args.defaultPkgs or null;
          inherit exportsTo;
          evaluate = evaluate args;
        };

      integration = final.caisson.integrations.mkIntegration {
        name = "caisson-colmena";
        class = "caisson-colmena";
        # What these return is a configuration, an attribute set that holds
        # the integration as `type` and is called as a function of
        # `{ name, parent }` through `__functor`: the parent that declares it under
        # `caisson.children.caisson-colmena.<name>` finalizes it.
        mkConfiguration =
          {
            # The colmena configuration's module: `meta`, and the
            # NixOS configurations under `caisson.children.nixos`. When
            # absent, the configuration registered under the
            # configuration's name
            # (`lib.caisson.configs.caisson-colmena.<name>`), if any.
            # Further modules of the class are selected with
            # `moduleImports`, from the registry.
            configModule ? null,
            # The system the colmena configuration is evaluated for,
            # `"x86_64-linux"`, from the systems in force where it is
            # declared, or null for none. `colmena eval` hands its
            # expression the package set for this system, and the NixOS
            # configurations nested in it are evaluated for it. A
            # colmena configuration without one takes the system of the
            # evaluating machine for `colmena eval`, which needs
            # `--impure`.
            system ? null,
            # The package set the configurations nested in this
            # configuration run on: a function that receives the package sets available
            # to each, by package config name, and returns the set to
            # run on. `colmena eval` hands its expression the set this
            # selects for the system of the colmena configuration.
            defaultPkgs ? null,
            # The colmena flake: a function of the dependencies passed
            # to mkLib that returns it, `dependencies:
            # dependencies.colmena`. When absent, resolved from the
            # composition's declarations. The NixOS configurations
            # nested in this configuration use the colmena source of the
            # caisson top for their `deployment` options.
            ecosystemSrc ? null,
            # The selection over the caisson-colmena class of the
            # registry. It replaces the default of the class, which is
            # every entry named `default` followed by what the
            # configurations above added.
            moduleImports ? null,
            # A selection added to that selection, whichever it is.
            extraModuleImports ? null,
            # Registered modules removed from the default selection of
            # the caisson-colmena class, matched by registry key: a
            # function of the configuration's lib,
            # `lib: [ lib.caisson.modules.caisson-colmena.<name> ]`.
            # Naming a module the default does not hold is not an
            # error. It does not remove a module beside `moduleImports`.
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
            system ? null,
            defaultPkgs ? null,
            ecosystemSrc ? null,
            moduleImports ? null,
            extraModuleImports ? null,
            excludedDefaultModuleImports ? null,
            tags ? null,
            extraTags ? null,
            excludedDefaultTags ? null,
            ecosystemArgs ? null,
          }@args:
          configuration args;
        # What the upstream-compatible colmena integration builds on, so
        # both integrations read colmena the same way and build the same
        # hive from what a colmena configuration exports.
        extra = {
          # The module declaring `meta`, the keys colmena's command reads.
          metaOptions = colmenaOptions;
          # The hive of an evaluated colmena configuration, from its
          # `config`, the colmena source, the package set of
          # `colmena eval`, and the `context` its messages name, such as
          # `lib.caisson.colmena`.
          inherit hiveOf;
          # The package set of `colmena eval` for a colmena
          # configuration, from its manifest. Its messages name the
          # integration of the manifest's `type`.
          inherit introspectPkgsOf;
          # How a colmena configuration is published: as `colmenaHive`.
          inherit exportsTo;
          # The colmena source of a configuration: `explicit` when given,
          # else what the composition declares or pins under the name
          # `colmena`, as recorded on `manifest`; refused when it is no
          # colmena flake.
          ecosystemSrcOf =
            { explicit, manifest }:
            resolveEcosystemSrc {
              inherit explicit manifest;
            };
          # Where that colmena source came from, from the same
          # arguments, as a manifest records it under
          # `ecosystems.colmena`.
          ecosystemAccountOf = { explicit, manifest }: ecosystemAccountOf { inherit explicit manifest; };
        };
      };
    in
    {
      caisson = (prev.caisson or { }) // {
        caisson-colmena =
          let
            prevNs = (prev.caisson or { }).caisson-colmena or { };
          in
          prevNs
          // integration.namespace
          // {
            types = (prevNs.types or { }) // integration.namespace.types;
          };
      };
    };

}
