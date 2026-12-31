# SPDX-License-Identifier: MIT
#
# The nixos-test integration: it owns the `nixosTest` class, the class
# of the test modules of the NixOS test framework, and evaluates it
# with `evalTest` from `nixos/lib` of a nixpkgs source tree. A test
# such as `nixos/tests/login.nix` of nixpkgs is a module of this
# class: it names the test, declares its nodes under `nodes.<name>`
# and gives the Python test script as `testScript`.
#
# A test is evaluated per system, once for each system its parent
# evaluates its children for. The package set the selection of the
# test picks for that system is the `hostPkgs` of the test framework,
# the set the test driver and the VMs run with, and its `pkgsLinux` is
# `node.pkgs`, the set the nodes run on. `pkgs.testers.runNixOSTest`
# of nixpkgs sets the two options the same way, so a test declared
# through this integration builds the same derivation as that call
# with the same test module.
#
# The test framework evaluates the nodes of a test itself:
# `nixos/lib/testing/nodes.nix` calls `nixos/lib/eval-config.nix` over
# the base modules of the framework and the definitions of
# `nodes.<name>`. The nodes are therefore no NixOS configurations of
# caisson. The manifest of the test records the modules each node is
# given as `declaration` events of the test that carry the name of the
# node.
#
# A test leaves the flake only as a check: its default check `test` is
# the run of the test driver, of the category `vm`, and no output
# attribute set publishes the test. A test nested in a NixOS
# configuration gets the result of the childless evaluation of that
# NixOS configuration as `nearest.nixos` of its manifest,
# `lib.caisson-core.evalManifest.nearest.nixos.value.config`, as a
# home-manager configuration declared there does.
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
      context = "lib.caisson.nixos-test.mkConfiguration";

      # The test framework lives in `nixos/lib/testing` of the source of
      # the NixOS module collection, the `nixos` key of the
      # composition, as the nixos integration resolves it.
      resolveEcosystemSrc = final.caisson.integrations.resolveEcosystemSrc ecosystem;
      ecosystemAccountOf = final.caisson.integrations.ecosystemAccountOf ecosystem;
      ecosystem = {
        name = "nixos";
        context = "caisson.nixos-test";
        holds = [ "nixos/lib/default.nix" ];
      };

      # The evaluator's call, on the lib and manifest the test is
      # evaluated with: `evalTest` over the framework modules of the
      # class, the selection and the configuration's module, with the
      # package set of the test. `evalTest` takes a single test module,
      # and `ecosystemArgs`, which only the pattern of the
      # `WithEcosystemArgs` variant admits, is merged over the
      # attributes of that module last, so `hostPkgs`, `node` and
      # `imports` can be set or replaced there.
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
            if name != null then "the NixOS test `${name}` for ${system}" else "this NixOS test for ${system}";

          pkgSets = selection.pkgSetsForSystem { inherit context what; } manifest system;
          # The set the test driver and the VMs run with.
          pkgs = selection.pkgSetOf { inherit context what; } manifest pkgSets;

          registry = lib.caisson.modules.nixosTest or { };
          frameworkModules = selection.frameworkModules "nixosTest" registry;
          moduleImports = selection.moduleImportsOf "nixosTest" { inherit lib manifest; } args;

          # The configuration's module: the module passed, else the
          # configuration registered under the name of the test
          # (`configs/nixos-test/<name>`).
          configModule = selection.configModuleOf {
            inherit lib name;
            integration = "nixos-test";
            configModule = args.configModule or null;
          };

          # The test framework names every derivation it builds after
          # the `name` of the test, which a test module usually sets.
          # A test declared under a name is named by it unless a
          # module of the test names it otherwise.
          nameModule = selection.caissonModule {
            key = "caisson.nixosTest.name";
            file = "caisson-nixos-test:name";
            module = {
              _file = "caisson-nixos-test:name";
              name = lib.mkDefault name;
            };
          };

          moduleList =
            frameworkModules
            ++ moduleImports registry
            ++ (if configModule == null then [ ] else [ configModule ])
            ++ (if name == null then [ ] else [ nameModule ]);

          # The library the test and its nodes are evaluated with.
          # `evalTest` calls `evalModules` of the library it is given
          # with no special arguments. The module system then hands
          # every module the library that `lib/modules.nix` closed
          # over, which is the fixpoint of nixpkgs and has none of what
          # the composition contributed, `lib.caisson` among it.
          # Applying `extend` to the composed library re-ties the
          # library of nixpkgs over a new fixpoint, and this library
          # takes its `modules`, `types` and `evalModules` from that
          # re-tied copy. Every module of the test receives this
          # library, with `lib.caisson` and the manifest of the test.
          # `nixos/lib/testing/nodes.nix` evaluates the nodes with the
          # library of the test, so the nodes receive it too.
          testLib = lib.extend (
            _self: super:
            lib
            // {
              inherit (super) modules types evalModules;
            }
          );

          # The test module `evalTest` receives. `pkgs.testers.runNixOSTest`
          # sets `hostPkgs` to the package set it belongs to and
          # `node.pkgs` to the `pkgsLinux` of that set, which is the set
          # itself on Linux and the set for the Linux system of the same
          # CPU on macOS.
          testModule = {
            imports = moduleList;
            hostPkgs = pkgs;
            node.pkgs = pkgs.pkgsLinux;
          }
          // (if (args.ecosystemArgs or null) != null then args.ecosystemArgs else { });

          deferred = final.caisson.integrations.deferOptionCheck manifest evaluation;
          inherit (deferred) value;
          evaluation = (import "${src}/nixos/lib" { lib = testLib; }).evalTest testModule;

          # The modules each node is given, as the definitions of
          # `nodes` in the modules of the test hold them, by the name of
          # the node. A module given as a value carries the file of the
          # definition, so its `declaration` event names that file. The
          # module system names the file of a definition in a module
          # that was given as a value with no file `lib.unknownModule`,
          # the string `<unknown-file>`, and such a module carries no
          # file.
          nodeModules = builtins.foldl' (
            byNode: definition:
            byNode
            // builtins.mapAttrs (
              node: module:
              (byNode.${node} or [ ])
              ++ [
                (
                  if builtins.isPath module || builtins.isString module then
                    module
                  else if builtins.isAttrs module && module ? key then
                    module
                  else if definition.file == lib.unknownModule then
                    module
                  else
                    {
                      _file = definition.file;
                      imports = [ module ];
                    }
                )
              ]
            ) definition.value
          ) { } deferred.options.nodes.definitionsWithLocations;
        in
        {
          inherit (deferred)
            value
            config
            options
            graph
            confirm
            ;
          # Where the test framework came from, as `src` was resolved.
          ecosystems.nixos = ecosystemAccountOf {
            explicit = args.ecosystemSrc or null;
            inherit manifest;
          };
          # What `evalTest` received: the module list of the test
          # framework, then the modules of the composition.
          modules = [
            (final.caisson.integrations.ecosystemUnit {
              key = "nixos-test";
              project = "nixpkgs";
              file = "nixos/lib/testing/default.nix";
            })
          ]
          ++ moduleList;
          # The modules of each node, as `declaration` events of the
          # test that carry the name of the node. A module from the
          # registry or a file is keyed as any module of a
          # configuration is. A module given as a value is keyed by
          # where the test declares it, `nodes.<node>/<index>`, with
          # its index among the modules of the node.
          events = builtins.concatMap (
            node:
            builtins.map
              (
                event:
                event
                // {
                  inherit node;
                }
                // (
                  if lib.hasPrefix "inline/" event.key then
                    { key = "nodes.${node}/${lib.removePrefix "inline/" event.key}"; }
                  else
                    { }
                )
              )
              (
                final.caisson.integrations.declarationEventsOf {
                  inherit lib;
                  modules = nodeModules.${node};
                }
              )
          ) (builtins.attrNames nodeModules);
          # The derivation that runs the test, the test driver, and the
          # driver that runs the test interactively, as the test
          # framework builds them.
          outputs = {
            test = value.config.test;
            driver = value.config.driver;
            driverInteractive = value.config.interactive.driver;
          };
        };

      configuration =
        args:
        final.caisson.integrations.mkModuleConfiguration {
          selection = {
            class = "nixosTest";
            inherit args;
          };
          type = "nixos-test";
          # A test is evaluated per system: it has an evaluation result
          # for each system its parent evaluates its children for.
          perSystem = true;
          defaultPkgs = args.defaultPkgs or null;
          # A test is published in no output attribute set: it leaves
          # the flake as its check alone.
          exportsTo = null;
          checks =
            { outputs, ... }:
            {
              test = {
                derivation = outputs.test;
                category = "vm";
                description = "the test driver starts the nodes of the test and the test script passes";
              };
            };
          evaluate = evaluate args;
        };

      integration = final.caisson.integrations.mkIntegration {
        name = "nixos-test";
        class = "nixosTest";
        # A test is always the child of another configuration, so it has
        # no `mkTopConfiguration`.
        /**
          Builds a NixOS test, a configuration of the `nixosTest`
          class.

          The result is a configuration, called with `{ name, parent }`.
          The configuration that declares it under
          `caisson.children.nixos-test.<name>` finalizes it.

          # Inputs

          Takes an attribute set with these attributes:

          `configModule` (Null | Module; default `null`)

          : The test module. When null, the configuration registered
            under the test name in `configs/nixos-test`. A test with
            nothing registered under its name is refused. A caisson top
            whose `mkLib` call passes no `name` is not refused when
            nothing is registered for the integration, and has no config
            module. Pass `configModule = { };` for none.

          `ecosystemSrc` (Null | (AttrSet -> AttrSet); default `null`)

          : The nixpkgs source tree that contains the test framework in
            `nixos/lib/testing`, as a function of the dependencies
            passed to `mkLib`, such as
            `dependencies: dependencies.nixpkgs`. When null, it is
            resolved from the composition under the `nixos` key.

          `defaultPkgs` (Null | (AttrSet -> AttrSet); default `null`)

          : The package set selection for the test driver and the VMs:
            a function that receives the package sets available where
            the test is declared, by package config name, each for the
            system the test is evaluated for, and returns the set. When
            null, the selection of the nearest configuration above
            applies, which for a test nested in a NixOS configuration
            is that NixOS configuration's set, and the package set
            named `default` where none above selects.

          `moduleImports` (Null | (Lib -> [Module]); default `null`)

          : The selection from `lib.caisson.modules.nixosTest`, as a
            function of the library that the configuration is evaluated
            with. It replaces the default selection, which is every
            entry named `default` followed by what the configurations
            above add.

          `extraModuleImports` (Null | (Lib -> [Module]); default `null`)

          : Modules added to the selection, whichever it is.

          `excludedDefaultModuleImports` (Null | (Lib -> [Module]); default `null`)

          : Registered modules removed from the default selection,
            matched by registry key, such as
            `lib: [ lib.caisson.modules.nixosTest.<name> ]`. A module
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
            # The test module. When absent, the configuration registered
            # under the name of the test
            # (`lib.caisson.configs.nixos-test.<name>`). A test with
            # nothing registered under its name is refused. A caisson top
            # whose `mkLib` call passes no `name` is not refused when
            # nothing is registered for the integration, and has no
            # config module. Pass `configModule = { };` for none. Further
            # modules of the class are selected with `moduleImports`,
            # from the registry.
            configModule ? null,
            # The nixpkgs source tree that holds the test framework in
            # `nixos/lib/testing`: a function of the dependencies passed
            # to mkLib that returns it, `dependencies:
            # dependencies.nixpkgs`. When absent, resolved from what the
            # composition declares for `nixos`.
            ecosystemSrc ? null,
            # The package set the test driver and the VMs run with: a
            # function that receives the package sets available where
            # the test is declared, by package config name, each for
            # the system the test is evaluated for, and returns the set.
            # When absent, the selection of the nearest configuration
            # above (for a test nested in a NixOS configuration, the set
            # of that NixOS configuration), and the set named `default`
            # where none above selects.
            defaultPkgs ? null,
            # The selection over the nixosTest class of the registry. It
            # replaces the default of the class, which is every entry
            # named `default` followed by what the configurations
            # above added.
            moduleImports ? null,
            # A selection added to that selection, whichever it is.
            extraModuleImports ? null,
            # Registered modules removed from the default selection of
            # the nixosTest class, matched by registry key: a function
            # of the configuration's lib,
            # `lib: [ lib.caisson.modules.nixosTest.<name> ]`. Naming a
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
          [`mkConfiguration`](lib.md#lib.caisson.nixos-test.mkConfiguration)
          with `ecosystemArgs`, attributes merged last over the test
          module that `evalTest` receives.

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

          : Attributes merged over the test module that `evalTest`
            receives.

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
        nixos-test =
          let
            prevNs = (prev.caisson or { }).nixos-test or { };
          in
          prevNs
          // integration.namespace
          // {
            types = (prevNs.types or { }) // integration.namespace.types;
          };
      };
    };

}
