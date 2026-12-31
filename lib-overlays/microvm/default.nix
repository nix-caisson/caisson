# SPDX-License-Identifier: MIT
#
# The microvm integration, the upstream-compatible one, declared as an
# alt over the nixos integration. A microvm configuration is a
# microvm.nix guest written as microvm.nix's users write one: a NixOS
# configuration that imports microvm.nix's guest module and sets its
# `microvm.*` options itself. The native integration, caisson-microvm,
# takes caisson's form: a caisson-microvm configuration whose guests
# are caisson NixOS configurations nested in the caisson-microvm
# configuration, which get microvm.nix's guest module through the
# default of the class.
#
# A configuration this integration makes is a NixOS configuration: the
# type of its manifest is `nixos`, the NixOS configuration that runs
# the guest declares it under `caisson.children.nixos.<name>`,
# and it is published as `nixosConfigurations.<name>`.
# caisson's `microvm-host` NixOS module tells a guest from any other
# NixOS configuration by its output `runner`, which only this
# integration publishes, and defines `microvm.vms.<name>` from it.
#
# A microvm configuration is evaluated as the nixos integration evaluates a NixOS configuration:
# eval-config over the composition the nixos integration publishes
# (`lib.caisson.nixos.compose`), with microvm.nix's guest module after
# the modules of that composition. So a microvm configuration gets what
# any caisson NixOS configuration gets, the framework modules of the
# nixos class and its default selection, and its modules are modules
# of the nixos class, registered with `lib.caisson.nixos.mkModule`. Its
# module, when it is given none, is the configuration registered as
# `configs/microvm/<name>`.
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
    # The nixos integration, whose composition and publishing this
    # integration builds on.
    ((mkLibOverlay ../nixos) // { key = "nixos"; })
    # The native microvm integration, whose resolution of the
    # microvm.nix source this integration builds on.
    ((mkLibOverlay ../caisson-microvm) // { key = "caisson-microvm"; })
  ];

  overlay =
    final: prev:
    let
      nixos = final.caisson.nixos;
      native = final.caisson.caisson-microvm;

      # The native integration's microvm.nix ecosystem, which a
      # configuration's `microvmSrc` selects.
      microvmEcosystem = native.ecosystem // {
        context = "lib.caisson.microvm.mkConfiguration";
        argument = "microvmSrc";
      };

      # The evaluator's call, on the lib and manifest the configuration
      # is evaluated with: eval-config over the composition of the nixos
      # class, with microvm.nix's guest module, for the configuration's
      # system. `ecosystemArgs`, which only the pattern of the
      # `WithEcosystemArgs` variant admits, is merged over the call last.
      evaluate =
        args: given:
        let
          common = nixos.compose {
            context = "lib.caisson.microvm.mkConfiguration";
            integration = "microvm";
          } given args;
          microvmSrc = final.caisson.integrations.resolveEcosystemSrc microvmEcosystem {
            explicit = args.microvmSrc or null;
            inherit (given) manifest;
          };
          guestModule = "${microvmSrc}/nixos-modules/microvm";
          callArgs = {
            modules = common.modules ++ [ guestModule ];
            inherit (common) specialArgs lib system;
          }
          // final.caisson.integrations.ecosystemArgsBeside { } args;
          deferred = final.caisson.integrations.deferOptionCheck given.manifest evaluation;
          inherit (deferred) value;
          evaluation = import "${common.src}/nixos/lib/eval-config.nix" callArgs;
        in
        {
          inherit (deferred)
            value
            config
            options
            graph
            confirm
            ;
          # Where the module collection and microvm.nix came from.
          ecosystems = {
            nixos = common.srcAccount;
            microvm = final.caisson.integrations.ecosystemAccountOf microvmEcosystem {
              explicit = args.microvmSrc or null;
              inherit (given) manifest;
            };
          };
          # What eval-config received: NixOS' module list, the modules
          # of the composition, then microvm.nix's guest module.
          modules = [
            (final.caisson.integrations.ecosystemUnit {
              key = "nixos";
              project = "nixpkgs";
              file = "nixos/modules/module-list.nix";
            })
          ]
          ++ common.modules
          ++ [
            (final.caisson.integrations.ecosystemUnit {
              key = "microvm";
              project = "microvm";
              file = "nixos-modules/microvm";
            })
          ];
          # What `nixos-rebuild` reads from a NixOS configuration, the
          # runner that microvm.nix builds for the guest, and the
          # guest's microvm.nix source. The NixOS configuration that
          # runs the guest installs the runner, and refuses the guest
          # when its source differs from the source of the microvm.nix
          # host module.
          outputs = {
            toplevel = value.config.system.build.toplevel;
            runner = value.config.microvm.declaredRunner;
            inherit microvmSrc;
          };
        };

      configuration =
        args:
        final.caisson.integrations.mkModuleConfiguration {
          # The modules of a microvm configuration are modules of the
          # nixos class, selected as a NixOS configuration selects
          # them.
          selection = {
            class = "nixos";
            integration = "microvm";
            inherit args;
          };
          # A configuration this alt integration makes is a
          # configuration of the integration that owns the class: it
          # is declared under `caisson.children.nixos`, published
          # where NixOS configurations are, and `nearest.nixos` for the
          # configurations nested in the guest.
          type = "nixos";
          # A guest is evaluated per system, as a NixOS configuration
          # is: for the system of the NixOS configuration that runs
          # it.
          perSystem = true;
          defaultPkgs = args.defaultPkgs or null;
          inherit (nixos) exportsTo;
          # A guest runs as a separate virtual computer. A configuration
          # with an activation nested in the guest checks its marker.
          activation = final.caisson.integrations.systemConfigurationActivation;
          # Each evaluation result of a microvm configuration checks that
          # its runner, the program microvm.nix builds to start the
          # guest, builds.
          checks =
            { outputs, ... }:
            {
              runner = {
                derivation = outputs.runner;
                category = "build";
                description = "the runner of the microvm configuration, which starts the guest, builds";
              };
            };
          evaluate = evaluate args;
        };
    in
    {
      caisson = (prev.caisson or { }) // {
        microvm =
          let
            prevNs = (prev.caisson or { }).microvm or { };
            integration = final.caisson.integrations.mkAltIntegration {
              name = "microvm";
              over = nixos;
              /**
                Builds a microvm.nix guest written as microvm.nix
                users write guests: a NixOS configuration whose modules
                set the microvm.nix guest module's `microvm.*` options.

                The result is a configuration of the `nixos`
                integration, called with `{ name, parent }`. The
                configuration that declares it under
                `caisson.children.nixos.<name>` finalizes it. It is
                evaluated with `lib.caisson.nixos.compose`'s module
                list, followed by the microvm.nix guest module.

                # Inputs

                Takes an attribute set with these attributes:

                `configModule` (Null | Module; default `null`)

                : The guest's module, a module of the `nixos` class
                  that sets the `microvm.*` options. When null, the
                  configuration registered under its name in
                  `configs/microvm`. A configuration with nothing
                  registered under its name is refused. A caisson top
                  whose `mkLib` call passes no `name` is not refused
                  when nothing is registered for the integration, and
                  has no config module. Pass `configModule = { };` for
                  none.

                `ecosystemSrc` (Null | (AttrSet -> AttrSet); default `null`)

                : The nixpkgs source for the guest, as a function of
                  the dependencies passed to `mkLib`, such as
                  `dependencies: dependencies.nixpkgs`. When null, it
                  is resolved from the composition, as for any NixOS
                  configuration.

                `microvmSrc` (Null | (AttrSet -> AttrSet); default `null`)

                : The microvm.nix flake or source tree, as a function
                  of the dependencies passed to `mkLib`, such as
                  `dependencies: dependencies.microvm`. When null, it
                  is resolved from the composition under the name
                  `microvm`. If that source is refused, the error names
                  `microvmSrc` and `lib.caisson.microvm.mkConfiguration`.

                `defaultPkgs` (Null | (AttrSet -> AttrSet); default `null`)

                : The package set selection for the guest: a function
                  that receives the package sets available where it is
                  declared, by package config name, and returns the set
                  to run on. When null, the selection of the nearest
                  configuration above applies.

                `moduleImports` (Null | (Lib -> [Module]); default `null`)

                : The selection from `lib.caisson.modules.nixos`, as a
                  function of the library that the configuration is
                  evaluated with. It replaces the default selection,
                  which is every entry named `default` followed by what
                  the configurations above add.

                `extraModuleImports` (Null | (Lib -> [Module]); default `null`)

                : Modules added to the selection, whichever it is.

                `excludedDefaultModuleImports` (Null | (Lib -> [Module]); default `null`)

                : Registered modules removed from the default
                  selection, matched by registry key, such as
                  `lib: [ lib.caisson.modules.nixos.<name> ]`. A module
                  missing from the default selection is not an error.
                  It removes nothing from `moduleImports`.

                `tags` (Null | [String]; default `null`)

                : The configuration's tags, in place of its default
                  tags.

                `extraTags` (Null | [String]; default `null`)

                : Tags added to the tags, whichever apply.

                `excludedDefaultTags` (Null | [String]; default `null`)

                : Tags removed from the default tags. It removes
                  nothing from `tags`.

                # Type

                ```
                mkConfiguration ::
                  {
                    configModule? :: Null | Module;
                    ecosystemSrc? :: Null | (AttrSet -> AttrSet);
                    microvmSrc? :: Null | (AttrSet -> AttrSet);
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
                  # The guest's module, a module of the nixos class that sets
                  # the `microvm.*` options as microvm.nix's guest module
                  # declares them. When absent, the configuration registered
                  # under the configuration's name for this integration
                  # (`lib.caisson.configs.microvm.<name>`). A configuration
                  # with nothing registered under its name is refused.
                  # A caisson top whose `mkLib` call passes no `name` is
                  # not refused when nothing is registered for the
                  # integration, and has no config module. Pass
                  # `configModule = { };` for none. Further
                  # modules of the class are selected with `moduleImports`,
                  # from the registry.
                  configModule ? null,
                  # The nixpkgs source tree: a function of the dependencies
                  # passed to mkLib that returns it, `dependencies:
                  # dependencies.nixpkgs`. When absent, resolved from the
                  # composition's declarations.
                  ecosystemSrc ? null,
                  # The microvm.nix flake or source tree: a function of the
                  # dependencies passed to mkLib that returns it,
                  # `dependencies: dependencies.microvm`. When absent,
                  # resolved from the composition's declarations under the
                  # name `microvm`.
                  microvmSrc ? null,
                  # The package set the guest runs on: a function that
                  # receives the package sets available where it is
                  # declared, by package config name, and returns the set to
                  # run on. When absent, the selection of the nearest
                  # configuration above.
                  defaultPkgs ? null,
                  # The selection over the nixos class of the registry. It
                  # replaces the default of the class, which is every entry
                  # named `default` followed by what the configurations
                  # above added.
                  moduleImports ? null,
                  # A selection added to that selection, whichever it is.
                  extraModuleImports ? null,
                  # Registered modules removed from the default
                  # selection of the nixos class, matched by registry
                  # key: a function of the configuration's lib,
                  # `lib: [ lib.caisson.modules.nixos.<name> ]`. Naming
                  # a module the default does not hold is not an
                  # error. It does not remove a module beside `moduleImports`.
                  excludedDefaultModuleImports ? null,
                  # The tags of the configuration, a list of strings,
                  # in place of its default tags.
                  tags ? null,
                  # Tags added to the tags, whichever apply.
                  extraTags ? null,
                  # Tags removed from the default tags. It does not remove a tag
                  # beside `tags`.
                  excludedDefaultTags ? null,
                }@args:
                configuration args;
              /**
                [`mkConfiguration`](lib.md#lib.caisson.microvm.mkConfiguration)
                with `ecosystemArgs`, which is merged over the NixOS
                `eval-config.nix` call last. Its `specialArgs` join the
                special argument that caisson supplies, `lib`, and may
                not use the name `lib`.

                # Inputs

                Takes an attribute set with the attributes of
                `mkConfiguration`, and `ecosystemArgs`:

                `configModule` (Null | Module; default `null`)

                : As for `mkConfiguration`.

                `ecosystemSrc` (Null | (AttrSet -> AttrSet); default `null`)

                : As for `mkConfiguration`.

                `microvmSrc` (Null | (AttrSet -> AttrSet); default `null`)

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

                : The arguments of the `eval-config.nix` call, merged
                  over the call that caisson composes.

                # Type

                ```
                mkConfigurationWithEcosystemArgs ::
                  {
                    configModule? :: Null | Module;
                    ecosystemSrc? :: Null | (AttrSet -> AttrSet);
                    microvmSrc? :: Null | (AttrSet -> AttrSet);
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
                  microvmSrc ? null,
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
          prevNs
          // integration
          // {
            types = (prevNs.types or { }) // integration.types;
          };
      };
    };

}
