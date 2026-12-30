# SPDX-License-Identifier: MIT
#
# The nixos-minimal integration, declared as an alt over the nixos
# integration: the minimal NixOS evaluator, `evalModules` from
# nixos/lib with no NixOS base modules, over the `nixos` class that
# integration owns and over the composed library. It carries
# constructors only: the class, its registration form and its
# composition belong to `lib.caisson.nixos`.
# With no base modules, the config module declares every option it
# uses, and the package set arrives as the `pkgs` module argument
# rather than through `nixpkgs.pkgs`.
{ mkLibOverlay, ... }:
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
      over =
        final.caisson.nixos
          or (throw "lib.caisson.nixos-minimal evaluates the nixos class and needs the nixos integration composed beside it.");

      # The evaluator's call, on the lib and manifest the configuration
      # is evaluated with: `evalModules` from nixos/lib over the
      # composition of the nixos class. `ecosystemArgs`, which only the
      # pattern of the `WithEcosystemArgs` variant admits, is merged over
      # the call last.
      evaluate =
        args: given:
        let
          common = over.compose {
            context = "lib.caisson.nixos-minimal.mkConfiguration";
            nixpkgsModule = false;
            integration = "nixos-minimal";
          } given args;
          callArgs = {
            prefix = if (args.prefix or null) == null then [ ] else args.prefix;
            modules = common.modules;
            specialArgs = common.specialArgs;
            # `nixos/lib/default.nix` of the nixpkgs source takes
            # `lib` and defaults it to `import ../../lib`, the
            # library of the source tree it lives in. It is the argument
            # of that file rather than of `evalModules`, so it is
            # read out of the call here and handed to the import;
            # the `WithEcosystemArgs` variant replaces it like any
            # other evaluator argument.
            lib = common.lib;
          }
          // final.caisson.integrations.ecosystemArgsBeside { } args;
          deferred = final.caisson.integrations.deferOptionCheck given.manifest (
            (import "${common.src}/nixos/lib" {
              inherit (callArgs) lib;
            }).evalModules
              (builtins.removeAttrs callArgs [ "lib" ])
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
          # Where the module collection came from, as `src` was resolved.
          ecosystems.nixos = common.srcAccount;
          # What evalModules received: the modules of the composition,
          # with no NixOS base modules.
          modules = common.modules;
        };

      configuration =
        args:
        final.caisson.integrations.mkModuleConfiguration {
          selection = {
            class = "nixos";
            integration = "nixos-minimal";
            inherit args;
          };
          # A configuration this alt integration makes is a
          # configuration of the integration that owns the class: it
          # is declared under `caisson.children.nixos`, published
          # where NixOS configurations are, and `nearest.nixos` for its
          # child configurations.
          type = "nixos";
          perSystem = true;
          defaultPkgs = args.defaultPkgs or null;
          inherit (over) exportsTo;
          evaluate = evaluate args;
        };
    in
    {
      caisson = (prev.caisson or { }) // {
        nixos-minimal =
          let
            prevNs = (prev.caisson or { }).nixos-minimal or { };
            integration = final.caisson.integrations.mkAltIntegration {
              name = "nixos-minimal";
              inherit over;
              # The arguments of `lib.caisson.nixos.mkConfiguration`,
              # documented there, plus `prefix`, and the same result: a
              # configuration, called with `{ name, parent }`. The
              # minimal evaluator takes no base modules;
              # lib.caisson.nixos.mkConfiguration evaluates with NixOS'
              # module list.
              mkConfiguration =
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
                  # The `prefix` of evalModules, the option path the
                  # evaluation sits at.
                  prefix ? null,
                }@args:
                configuration args;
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
                  prefix ? null,
                  ecosystemArgs ? null,
                }@args:
                configuration args;
              # A minimal configuration that is a caisson top, as
              # `lib.caisson.nixos.mkTopConfiguration` returns it.
              top = final.caisson.integrations.topValue;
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
