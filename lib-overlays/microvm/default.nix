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
              # What these return is a configuration, an attribute set that
              # holds the integration as `type` and is called as a function of
              # `{ name, parent }` through `__functor`: the configuration that declares it under
              # `caisson.children.nixos.<name>` finalizes it.
              mkConfiguration =
                {
                  # The guest's module, a module of the nixos class that sets
                  # the `microvm.*` options as microvm.nix's guest module
                  # declares them. When absent, the configuration registered
                  # under the configuration's name for this integration
                  # (`lib.caisson.configs.microvm.<name>`), if any. Further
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
              # The same arguments and `ecosystemArgs`, the evaluator's
              # arguments merged over the composed call last. Its
              # `specialArgs` join the special argument caisson supplies,
              # `lib`, which it may not name.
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
