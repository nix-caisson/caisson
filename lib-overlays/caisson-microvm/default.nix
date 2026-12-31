# SPDX-License-Identifier: MIT
#
# The caisson-microvm integration, the native microvm.nix integration:
# it owns the `caisson-microvm` class. A caisson-microvm configuration
# holds guests that a NixOS host runs as microvm.nix virtual machines.
# The NixOS configuration of the host declares it as
# `caisson.children.caisson-microvm.<name>`, and it declares its
# guests as NixOS configurations, under `caisson.children.nixos`.
# Each guest sets its `microvm.*` options in the modules of the guest.
#
# The evaluation is an `evalModules` call of caisson over the start
# options, the framework modules, the selection and the configuration's
# module. The start options, `autostart` and `restartIfChanged`, say
# how the host starts the guests. caisson's `microvm-host` NixOS module
# defines them as microvm.nix's `microvm.vms.<guest>.autostart` and
# `microvm.vms.<guest>.restartIfChanged`.
#
# The default module of the class adds caisson's `microvm-guest` NixOS
# module to the nearest NixOS configurations nested in the
# caisson-microvm configuration, the guests. That module imports microvm.nix's guest module from the
# microvm.nix source this configuration resolved. caisson's
# `microvm-host` NixOS module is what a host selects to run the guests:
# it imports microvm.nix's host module and defines microvm.nix's
# `microvm.vms.<guest>` from them.
#
# A caisson-microvm configuration is not published itself. Its guests
# are published as `nixosConfigurations.<guest>`.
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

      resolveEcosystemSrc = final.caisson.integrations.resolveEcosystemSrc ecosystem;
      ecosystem = {
        name = "microvm";
        context = "lib.caisson.caisson-microvm";
        # A microvm.nix flake or source tree holds the guest module at
        # `nixos-modules/microvm` and the host module at
        # `nixos-modules/host`.
        holds = [
          "nixos-modules/microvm/default.nix"
          "nixos-modules/host/default.nix"
        ];
      };

      # The microvm.nix source of a configuration: `explicit` when
      # given, else what the composition declares or pins under the
      # name `microvm`, as recorded on `manifest`.
      ecosystemSrcOf =
        { explicit, manifest }:
        resolveEcosystemSrc {
          inherit explicit manifest;
        };

      # Where that microvm.nix source came from, from the same
      # arguments, as a manifest records it under `ecosystems.microvm`.
      ecosystemAccountOf =
        { explicit, manifest }:
        final.caisson.integrations.ecosystemAccountOf ecosystem { inherit explicit manifest; };

      # The options of the class: how the host starts the guests.
      startOptions =
        { lib, ... }:
        {
          options = {
            autostart = lib.mkOption {
              type = lib.types.bool;
              default = false;
              description = ''
                Whether the host starts the guests when it boots, as
                microvm.nix's `microvm.vms.<guest>.autostart` takes it. When
                false, a guest runs only after its unit
                `microvm@<guest>.service` is started.
              '';
            };
            restartIfChanged = lib.mkOption {
              type = lib.types.bool;
              default = true;
              description = ''
                Whether switching the host to a new generation restarts a
                running guest whose configuration changed, as microvm.nix's
                `microvm.vms.<guest>.restartIfChanged` takes it.
              '';
            };
          };
        };

      # The evaluator's call, on the lib the configuration is evaluated with:
      # the start options, the framework modules of the class, the
      # selection and the configuration's module, with the composed
      # library as the `lib` special argument. `ecosystemArgs`,
      # which only the pattern of the `WithEcosystemArgs` variant admits,
      # is merged over the call last.
      evaluate =
        args:
        { lib, manifest }:
        let
          selection = lib.caisson.integrations;
          src = ecosystemSrcOf {
            explicit = args.ecosystemSrc or null;
            inherit manifest;
          };
          registry = lib.caisson.modules.caisson-microvm or { };
          frameworkModules = selection.frameworkModules "caisson-microvm" registry;
          moduleImports = selection.moduleImportsOf "caisson-microvm" { inherit lib manifest; } args;

          # The configuration's module: the module passed, else the
          # configuration registered under the configuration's name
          # (`configs/caisson-microvm/<name>`).
          name = manifest.name or null;
          configModule = selection.configModuleOf {
            inherit lib name;
            integration = "caisson-microvm";
            configModule = args.configModule or null;
          };

          moduleList = [
            (selection.caissonModule {
              key = "caisson.caisson-microvm.startOptions";
              file = "caisson-caisson-microvm:startOptions";
              module = startOptions;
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
            context = "lib.caisson.caisson-microvm.mkConfigurationWithEcosystemArgs";
          } { inherit lib; } args;
          evaluation = lib.evalModules (
            {
              class = "caisson-microvm";
              specialArgs = special.value;
              modules = moduleList ++ special.modules;
            }
            // selection.ecosystemArgsBeside { } args
          );
          inherit (evaluated) config;
        in
        {
          inherit (deferred)
            value
            config
            options
            graph
            confirm
            ;
          # Where microvm.nix came from, as `src` was resolved.
          ecosystems.microvm = ecosystemAccountOf {
            explicit = args.ecosystemSrc or null;
            inherit manifest;
          };
          # What evalModules received: the start options, the framework
          # module of the class, the modules selected from the registry
          # and the configuration's module.
          modules = moduleList;
          # What the guests and the host read. `ecosystemSrc` is the
          # microvm.nix source the guests import the guest module from.
          # `start` is how the host starts the guests.
          outputs = {
            ecosystemSrc = src;
            start = {
              inherit (config) autostart restartIfChanged;
            };
          };
        };

      configuration =
        args:
        final.caisson.integrations.mkModuleConfiguration {
          selection = {
            class = "caisson-microvm";
            inherit args;
          };
          type = "caisson-microvm";
          defaultPkgs = args.defaultPkgs or null;
          evaluate = evaluate args;
        };

      integration = final.caisson.integrations.mkIntegration {
        name = "caisson-microvm";
        class = "caisson-microvm";
        /**
          Builds a caisson-microvm configuration: the guests that a
          NixOS configuration runs as microvm.nix virtual machines,
          declared as NixOS configurations under
          `caisson.children.nixos`.

          The result is a configuration, called with `{ name, parent }`.
          The NixOS configuration that declares it under
          `caisson.children.caisson-microvm.<name>` finalizes it.

          # Inputs

          Takes an attribute set with these attributes:

          `configModule` (Null | Module; default `null`)

          : The caisson-microvm configuration's module: the start
            options and the guests under `caisson.children.nixos`. When
            null, the configuration registered under its name in
            `configs/caisson-microvm`. A configuration with nothing
            registered under its name is refused. A caisson top whose
            `mkLib` call passes no `name` is not refused when nothing is
            registered for the integration, and has no config module.
            Pass `configModule = { };` for none.

          `defaultPkgs` (Null | (AttrSet -> AttrSet); default `null`)

          : The package set selection for the guests: a function that
            receives the package sets available to each, by package
            config name, and returns the set to run on.

          `ecosystemSrc` (Null | (AttrSet -> AttrSet); default `null`)

          : The microvm.nix flake or source tree, as a function of the
            dependencies passed to `mkLib`, such as
            `dependencies: dependencies.microvm`. When null, it is
            resolved from the composition under the name `microvm`.

          `moduleImports` (Null | (Lib -> [Module]); default `null`)

          : The selection from the `caisson-microvm` class of
            `lib.caisson.modules`, as a function of the library that
            the configuration is evaluated with. It replaces the
            default selection, which is every entry named `default`
            followed by what the configurations above add.

          `extraModuleImports` (Null | (Lib -> [Module]); default `null`)

          : Modules added to the selection, whichever it is.

          `excludedDefaultModuleImports` (Null | (Lib -> [Module]); default `null`)

          : Registered modules removed from the default selection,
            matched by registry key, such as
            `lib: [ lib.caisson.modules.caisson-microvm.<name> ]`. A
            module that the default does not hold is not an error. It
            removes no module beside `moduleImports`.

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
              configModule? :: Null | Module;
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
            # The caisson-microvm configuration's module: the start
            # options and the guests under `caisson.children.nixos`.
            # When absent, the configuration registered under the
            # configuration's name
            # (`lib.caisson.configs.caisson-microvm.<name>`). A
            # configuration with nothing registered under its name is
            # refused. A caisson top whose `mkLib` call passes no `name`
            # is not refused when nothing is registered for the
            # integration, and has no config module. Pass
            # `configModule = { };` for none.
            # Further modules of the class are selected with
            # `moduleImports`, from the registry.
            configModule ? null,
            # The package set the guests run on: a function that
            # receives the package sets available to each, by package
            # config name, and returns the set to run on.
            defaultPkgs ? null,
            # The microvm.nix flake or source tree: a function of the
            # dependencies passed to mkLib that returns it,
            # `dependencies: dependencies.microvm`. When absent,
            # resolved from the composition's declarations.
            ecosystemSrc ? null,
            # The selection over the caisson-microvm class of the
            # registry. It replaces the default of the class, which is
            # every entry named `default` followed by what the
            # configurations above added.
            moduleImports ? null,
            # A selection added to that selection, whichever it is.
            extraModuleImports ? null,
            # Registered modules removed from the default selection of
            # the caisson-microvm class, matched by registry key: a
            # function of the configuration's lib,
            # `lib: [ lib.caisson.modules.caisson-microvm.<name> ]`.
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
        /**
          [`mkConfiguration`](lib.md#lib.caisson.caisson-microvm.mkConfiguration)
          with `ecosystemArgs`, which is merged over the `evalModules`
          call last. Its `specialArgs` join the special argument that
          caisson supplies, `lib`, which it may not name.

          # Inputs

          Takes an attribute set with the attributes of
          `mkConfiguration`, and `ecosystemArgs`:

          `configModule` (Null | Module; default `null`)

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
              configModule? :: Null | Module;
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
            configModule ? null,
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
        # What the upstream-compatible microvm integration builds on,
        # so it reads microvm.nix as this integration does.
        extra = {
          # The microvm.nix ecosystem: its key and the files a source
          # holds. The microvm integration resolves it with a different
          # `context` and `argument`.
          inherit ecosystem;
        };
      };
    in
    {
      caisson = (prev.caisson or { }) // {
        caisson-microvm =
          let
            prevNs = (prev.caisson or { }).caisson-microvm or { };
          in
          prevNs
          // integration.namespace
          // {
            types = (prevNs.types or { }) // integration.namespace.types;
          };
      };
    };

}
