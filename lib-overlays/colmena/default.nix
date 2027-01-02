# SPDX-License-Identifier: MIT
#
# The colmena integration, the upstream-compatible colmena integration:
# it takes a hive in the format colmena evaluates, `meta`, `defaults` and a
# module or list of modules per node, and turns each node into a caisson
# NixOS configuration nested in the colmena configuration. The native
# integration, caisson-colmena, takes caisson's form instead.
#
# A node is built as colmena builds it, from colmena's deployment,
# assertion and key modules, the `defaults` of the hive and the modules
# of the node, with the special arguments `name`, `nodes`,
# `meta.specialArgs` and `meta.nodeSpecialArgs.<node>`. It runs on
# `meta.nodeNixpkgs.<node>`, else `meta.nixpkgs`, else the package set
# caisson selects for it. As a caisson NixOS
# configuration the node also gets what caisson's NixOS evaluator gives
# any configuration: the framework modules and the default selection.
#
# `nodes` is what colmena hands its nodes: every node, so that a node
# can use the settings of another. The colmena configuration builds it
# in its full evaluation, from the NixOS configurations its manifest
# holds as children (`lib.caisson-core.evalManifest`), and hands it to
# each node as a special argument. A loop among nodes that refer to
# each other is a Nix infinite recursion, as it is in colmena.
#
# The colmena configuration builds the hive from the NixOS
# configurations it exports, as caisson-colmena does, and is
# published as `colmenaHive`.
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
    # The native colmena integration, whose `meta` options, hive and
    # publishing this integration builds on.
    ((mkLibOverlay ../caisson-colmena) // { key = "caisson-colmena"; })
  ];

  overlay =
    final: prev:
    let
      native = final.caisson.caisson-colmena;

      # The names colmena's hive format reserves: a node may take none
      # of them.
      reservedNames = [
        "defaults"
        "network"
        "meta"
      ];

      # The keys of `meta` that say how the nodes are evaluated, which
      # this integration uses itself; the other keys are the options
      # of the class.
      evaluationMetaKeys = [
        "nixpkgs"
        "nodeNixpkgs"
        "specialArgs"
        "nodeSpecialArgs"
      ];

      # The hive as colmena evaluates it: an attribute set, or a function
      # called with an empty attribute set. `network` is the older name
      # of `meta`.
      hiveOf =
        rawHive:
        let
          hive =
            if builtins.isFunction rawHive || rawHive ? __functor then
              rawHive { }
            else if builtins.isAttrs rawHive then
              rawHive
            else
              throw "caisson.colmena: `hive` must be an attribute set, or a function returning one.";
          meta =
            if hive ? meta && hive ? network then
              throw "caisson.colmena: the hive declares both `meta` and `network`; `network` is the older name of `meta`."
            else
              hive.meta or hive.network or { };
        in
        if hive ? __schema then
          throw "caisson.colmena: `hive` is an evaluated hive; pass the hive declaration, not `colmenaHive`."
        else
          {
            inherit meta;
            defaults = hive.defaults or { };
            nodes = builtins.mapAttrs (_: configs: if builtins.isList configs then configs else [ configs ]) (
              builtins.removeAttrs hive reservedNames
            );
          };

      # The package set a node runs on, from `meta.nodeNixpkgs.<node>`,
      # else `meta.nixpkgs`, as `value`, or null for the set caisson
      # selects. It must be a package set already built, as colmena
      # requires in a flake: caisson hands it to NixOS whole. Any other
      # value is refused: `value` is null, so the node is evaluated on
      # the set caisson selects, and `modules` holds a `refusalModule`
      # that fails the outputs of the node alone. `modules` is empty
      # where nothing is refused.
      nodePkgsOf =
        hive: name:
        let
          what =
            if (hive.meta.nodeNixpkgs or { }) ? ${name} then "meta.nodeNixpkgs.${name}" else "meta.nixpkgs";
          given = (hive.meta.nodeNixpkgs or { }).${name} or (hive.meta.nixpkgs or null);
        in
        if given == null then
          {
            value = null;
            modules = [ ];
          }
        else if builtins.isAttrs given && given ? stdenv && !(given ? outputs) then
          {
            value = given;
            modules = [ ];
          }
        else
          {
            value = null;
            modules = [
              (final.caisson.integrations.refusalModule ''
                caisson.colmena: `${what}` must be a package set that is
                already built, such as one of caisson's package sets, not a path to nixpkgs,
                a nixpkgs function or an uninitialized flake input.
              '')
            ];
          };

      # The modules of a node, as colmena gives them: its deployment,
      # assertion and key modules, the `defaults` of the hive and the
      # modules of the node.
      nodeModules =
        src: hive: configs:
        [
          src.nixosModules.deploymentOptions
          src.nixosModules.assertionModule
          src.nixosModules.keyChownModule
          src.nixosModules.keyServiceModule
          hive.defaults
        ]
        ++ configs;

      # The arguments of the NixOS configuration of a node, for the
      # `WithEcosystemArgs` variant: its modules, the special arguments
      # colmena gives it, and the package set it runs on when the hive
      # names one.
      nodeArgs =
        src: hive: nodes: name: extraModules:
        let
          given = nodePkgsOf hive name;
          pkgs = given.value;
        in
        {
          # Keyed as a module of the integration, so the history of the
          # node names it.
          configModule = final.caisson.integrations.caissonModule {
            key = "caisson.colmena.node";
            file = "caisson-colmena:node";
            module = {
              imports = nodeModules src hive hive.nodes.${name} ++ extraModules ++ given.modules;
            };
          };
          ecosystemArgs.specialArgs = {
            inherit name nodes;
          }
          // (hive.meta.specialArgs or { })
          // ((hive.meta.nodeSpecialArgs or { }).${name} or { });
        }
        // (if pkgs == null then { } else { defaultPkgs = _pkgSets: pkgs; });

      # The module of the colmena configuration: the keys of `meta` the
      # class declares, and a child NixOS configuration for
      # each node.
      hiveModule =
        src: hive:
        { lib, ... }:
        let
          # The nodes as the `nodes` special argument: the values of
          # the NixOS configurations nested in this colmena
          # configuration. This module runs in the full evaluation of
          # the colmena configuration, whose manifest
          # (`lib.caisson-core.evalManifest`) holds those
          # configurations as its children, and each node receives
          # them through its special arguments.
          full = lib.caisson-core.evalManifest;
          nodes =
            builtins.foldl'
              (
                found: system:
                found
                // builtins.mapAttrs (_: node: node.value) (full.children.system.${system}.children.nixos or { })
              )
              (builtins.mapAttrs (_: node: node.value) (full.children.nixos or { }))
              (builtins.attrNames (full.children.system or { }));
        in
        {
          meta = builtins.removeAttrs hive.meta evaluationMetaKeys;
          caisson.children.nixos = builtins.mapAttrs (
            name: _: lib.caisson.nixos.mkConfigurationWithEcosystemArgs (nodeArgs src hive nodes name [ ])
          ) hive.nodes;
        };

      # The evaluator's call, on the lib the configuration is evaluated with:
      # the `meta` options, the framework modules of the class, the
      # selection and the module made from the hive, with the composed
      # library as the `lib` special argument.
      # `ecosystemArgs`, which only the pattern of the `WithEcosystemArgs`
      # variant admits, is merged over the call last.
      evaluate =
        args:
        { lib, manifest }:
        let
          selection = lib.caisson.integrations;
          src = native.ecosystemSrcOf {
            explicit = args.ecosystemSrc or null;
            inherit manifest;
          };
          hive = hiveOf args.hive;
          registry = lib.caisson.modules.colmena or { };
          frameworkModules = selection.frameworkModules "colmena" registry;
          moduleImports = selection.moduleImportsOf "colmena" { inherit lib manifest; } args;
          moduleList = [
            (selection.caissonModule {
              key = "caisson.colmena.metaOptions";
              file = "caisson-colmena:metaOptions";
              module = native.metaOptions;
            })
          ]
          ++ frameworkModules
          ++ moduleImports registry
          ++ [
            (selection.caissonModule {
              key = "caisson.colmena.hive";
              file = "caisson-colmena:hive";
              module = hiveModule src hive;
            })
          ];

          deferred = final.caisson.integrations.deferOptionCheck manifest evaluation;
          evaluated = deferred.value;
          # The special arguments, and the module that refuses the
          # configuration where they name one caisson supplies.
          special = selection.ecosystemSpecialArgsOf {
            context = "caisson.colmena";
          } { inherit lib; } args;
          evaluation = lib.evalModules (
            {
              class = "colmena";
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
          ecosystems.colmena = native.ecosystemAccountOf {
            explicit = args.ecosystemSrc or null;
            inherit manifest;
          };
          # What evalModules received: the options of the class, the
          # framework module of the class, the modules selected from
          # the registry and the module made from the hive. Each node is
          # a separate NixOS configuration, and the history of the node
          # records the modules NixOS received. `ecosystemArgs` can give
          # other modules in place of the list.
          modules = final.caisson.integrations.evaluatedModulesOf { } args moduleList;
          outputs.hive = native.hiveOf {
            context = "caisson.colmena";
            inherit src;
            inherit (evaluated) config;
            pkgs = hive.meta.nixpkgs or (native.introspectPkgsOf manifest);
          };
        };

      configuration =
        args:
        final.caisson.integrations.mkModuleConfiguration {
          selection = {
            class = "colmena";
            inherit args;
          };
          type = "colmena";
          system = args.system or null;
          defaultPkgs = args.defaultPkgs or null;
          inherit (native) exportsTo;
          evaluate = evaluate args;
        };

      integration = final.caisson.integrations.mkIntegration {
        name = "colmena";
        class = "colmena";
        /**
          Builds a colmena configuration from a hive in the format
          that colmena evaluates. Each node becomes a NixOS configuration
          nested in the colmena configuration.

          The result is a configuration, called with `{ name, parent }`.
          The configuration that declares it under
          `caisson.children.colmena.<name>` finalizes it. Messages about
          the hive open with `caisson.colmena:`. The expression that
          `colmena eval` evaluates receives `meta.nixpkgs` as `pkgs`
          when the hive names it. Otherwise it receives the package set
          that
          [`lib.caisson.caisson-colmena.introspectPkgsOf`](lib.md#lib.caisson.caisson-colmena.introspectPkgsOf)
          picks.

          # Inputs

          Takes an attribute set with these attributes:

          `hive` (AttrSet | (AttrSet -> AttrSet); _required_)

          : The hive, in the format that colmena evaluates: `meta` (or
            `network`, its older name), `defaults`, and a module or
            list of modules for each node. It is an attribute set, or a
            function that returns one, as colmena accepts. An evaluated
            hive, such as `colmenaHive`, is refused.

          `system` (Null | String; default `null`)

          : The system that the colmena configuration is evaluated
            for, as in `caisson-colmena`. Its nodes are evaluated for
            it. Where the hive names no `meta.nixpkgs`, the expression
            that `colmena eval` evaluates receives the package set for
            it.

          `defaultPkgs` (Null | (AttrSet -> AttrSet); default `null`)

          : The package set selection for a node for which the hive
            names no package set: a function that receives the package
            sets available to the node, by package config name, and
            returns the set to run on.

          `ecosystemSrc` (Null | (AttrSet -> AttrSet); default `null`)

          : The colmena flake, as a function of the dependencies passed
            to `mkLib`, such as `dependencies: dependencies.colmena`.
            When null, it is resolved from the composition.

          `moduleImports` (Null | (Lib -> [Module]); default `null`)

          : The selection from the `colmena` class of
            `lib.caisson.modules`, as a function of the library that
            the configuration is evaluated with. It replaces the
            default selection, which is every entry named `default`
            followed by what the configurations above add.

          `extraModuleImports` (Null | (Lib -> [Module]); default `null`)

          : Modules added to the selection, whichever it is.

          `excludedDefaultModuleImports` (Null | (Lib -> [Module]); default `null`)

          : Registered modules removed from the default selection,
            matched by registry key, such as
            `lib: [ lib.caisson.modules.colmena.<name> ]`. A module
            that the default does not hold is not an error. It removes
            no module beside `moduleImports`.

          `tags` (Null | [String]; default `null`)

          : The tags of the configuration, in place of its default
            tags.

          `extraTags` (Null | [String]; default `null`)

          : Tags added to the tags, whichever apply.

          `excludedDefaultTags` (Null | [String]; default `null`)

          : Tags removed from the default tags. It removes no tag
            beside `tags`.

          # Type

          ```
          mkConfiguration ::
            {
              hive :: AttrSet | (AttrSet -> AttrSet);
              system? :: Null | String;
              defaultPkgs? :: Null | (AttrSet -> AttrSet);
              ecosystemSrc? :: Null | (AttrSet -> AttrSet);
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
            # The hive, in the format colmena evaluates: `meta`, `defaults`
            # and a module or list of modules per node. An attribute
            # set, or a function returning one.
            hive,
            # The system the colmena configuration is evaluated for,
            # `"x86_64-linux"`, from the systems in force where it is
            # declared, or null for none. When the hive names no
            # `meta.nixpkgs`, `colmena eval` hands its expression the
            # package set for this system, and the nodes are evaluated
            # for it. A colmena configuration with neither takes the
            # system of the evaluating machine for `colmena eval`,
            # which needs `--impure`.
            system ? null,
            # The package set the nodes run on when the hive names
            # none: a function that receives the package sets available
            # to each, by package config name, and returns the set to
            # run on. `colmena eval` hands its expression `meta.nixpkgs`,
            # else the set this selects for the system of the colmena
            # configuration.
            defaultPkgs ? null,
            # The colmena flake: a function of the dependencies passed
            # to mkLib that returns it, `dependencies:
            # dependencies.colmena`. When absent, resolved from what the
            # composition declares.
            ecosystemSrc ? null,
            # The selection over the colmena class of the registry. It
            # replaces the default of the class, which is every entry
            # named `default` followed by what the configurations above
            # added.
            moduleImports ? null,
            # A selection added to that selection, whichever it is.
            extraModuleImports ? null,
            # Registered modules removed from the default selection of
            # the colmena class, matched by registry key: a function of
            # the configuration's lib,
            # `lib: [ lib.caisson.modules.colmena.<name> ]`. Naming a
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
          [`mkConfiguration`](lib.md#lib.caisson.colmena.mkConfiguration)
          with `ecosystemArgs`, which is merged over the `evalModules`
          call for the colmena configuration last. Its `specialArgs`
          join the special argument that caisson supplies, `lib`, which
          it may not name.

          # Inputs

          Takes an attribute set with the attributes of
          `mkConfiguration`, and `ecosystemArgs`:

          `hive` (AttrSet | (AttrSet -> AttrSet); _required_)

          : As for `mkConfiguration`.

          `system` (Null | String; default `null`)

          : As for `mkConfiguration`.

          `defaultPkgs` (Null | (AttrSet -> AttrSet); default `null`)

          : As for `mkConfiguration`.

          `ecosystemSrc` (Null | (AttrSet -> AttrSet); default `null`)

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
              hive :: AttrSet | (AttrSet -> AttrSet);
              system? :: Null | String;
              defaultPkgs? :: Null | (AttrSet -> AttrSet);
              ecosystemSrc? :: Null | (AttrSet -> AttrSet);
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
            hive,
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
      };
    in
    {
      caisson = (prev.caisson or { }) // {
        colmena =
          let
            prevNs = (prev.caisson or { }).colmena or { };
          in
          prevNs
          // integration.namespace
          // {
            types = (prevNs.types or { }) // integration.namespace.types;
          };
      };
    };

}
