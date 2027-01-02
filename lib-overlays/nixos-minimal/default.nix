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
          or (throw "caisson.nixos-minimal: this integration evaluates the nixos class and needs the nixos integration composed beside it.");

      # The evaluator's call, on the lib and manifest the configuration
      # is evaluated with: `evalModules` from nixos/lib over the
      # composition of the nixos class. `ecosystemArgs`, which only the
      # pattern of the `WithEcosystemArgs` variant admits, is merged over
      # the call last.
      evaluate =
        args: given:
        let
          common = over.compose {
            context = "caisson.nixos-minimal";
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
            # taken out of the call here and handed to the import;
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
          # with no NixOS base modules, or the modules that
          # `ecosystemArgs` gives in their place.
          modules = final.caisson.integrations.evaluatedModulesOf { } args common.modules;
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
              /**
                Builds a nixos-minimal configuration, which evaluates
                NixOS modules without the NixOS base modules.

                It takes the arguments of
                [`lib.caisson.nixos.mkConfiguration`](lib.md#lib.caisson.nixos.mkConfiguration),
                and `prefix`. It returns the same kind of result, a
                configuration whose manifest has the evaluation result as
                `value`. The system and the package set come from the
                composition as they do there.

                The evaluator is `evalModules` from `nixos/lib` in its
                nixpkgs source, with no NixOS base modules. So the config
                module declares any options it uses, and the package set
                is passed as the `pkgs` module argument, not through
                `nixpkgs.pkgs`. When `configModule` is null, the config
                module is the configuration registered under the
                configuration name, `lib.caisson.configs.nixos-minimal.<name>`.
                A configuration with nothing registered under its name is
                refused. A top configuration whose `mkLib` call passes no
                `name` is not refused when nothing is registered for the
                integration, and has no config module.

                # Inputs

                Takes an attribute set with these attributes:

                `configModule` (Null | Module; default `null`)

                : As for `lib.caisson.nixos.mkConfiguration`.

                `ecosystemSrc` (Null | (AttrSet -> Source); default `null`)

                : As for `lib.caisson.nixos.mkConfiguration`.

                `defaultPkgs` (Null | (AttrSet -> Pkgs); default `null`)

                : As for `lib.caisson.nixos.mkConfiguration`.

                `moduleImports` (Null | (Lib -> [Module]); default `null`)

                : As for `lib.caisson.nixos.mkConfiguration`.

                `extraModuleImports` (Null | (Lib -> [Module]); default `null`)

                : As for `lib.caisson.nixos.mkConfiguration`.

                `excludedDefaultModuleImports` (Null | (Lib -> [Module]); default `null`)

                : As for `lib.caisson.nixos.mkConfiguration`.

                `tags` (Null | [String]; default `null`)

                : As for `lib.caisson.nixos.mkConfiguration`.

                `extraTags` (Null | [String]; default `null`)

                : As for `lib.caisson.nixos.mkConfiguration`.

                `excludedDefaultTags` (Null | [String]; default `null`)

                : As for `lib.caisson.nixos.mkConfiguration`.

                `prefix` (Null | [String]; default `null`)

                : The `prefix` of `evalModules`, the option path that the
                  evaluation sits under. Null passes `[ ]`.

                # Type

                ```
                mkConfiguration ::
                  {
                    configModule? :: Null | Module;
                    ecosystemSrc? :: Null | (AttrSet -> Source);
                    defaultPkgs? :: Null | (AttrSet -> Pkgs);
                    moduleImports? :: Null | (Lib -> [Module]);
                    extraModuleImports? :: Null | (Lib -> [Module]);
                    excludedDefaultModuleImports? :: Null | (Lib -> [Module]);
                    tags? :: Null | [String];
                    extraTags? :: Null | [String];
                    excludedDefaultTags? :: Null | [String];
                    prefix? :: Null | [String];
                  }
                  -> Configuration
                ```
              */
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
                  prefix ? null,
                }@args:
                configuration args;
              /**
                The variant of
                [`mkConfiguration`](lib.md#lib.caisson.nixos-minimal.mkConfiguration)
                that also takes `ecosystemArgs`, the arguments of the
                `evalModules` call merged over the composed call last
                (`prefix`, `modules`). Its `specialArgs` join the special
                argument that caisson supplies, `lib`. A special argument
                named `lib` is refused.

                # Inputs

                Takes an attribute set with these attributes:

                `configModule` (Null | Module; default `null`)

                : As for `mkConfiguration`.

                `ecosystemSrc` (Null | (AttrSet -> Source); default `null`)

                : As for `mkConfiguration`.

                `defaultPkgs` (Null | (AttrSet -> Pkgs); default `null`)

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

                `prefix` (Null | [String]; default `null`)

                : As for `mkConfiguration`.

                `ecosystemArgs` (Null | AttrSet; default `null`)

                : Merged over the composed `evalModules` call, last.

                # Type

                ```
                mkConfigurationWithEcosystemArgs ::
                  {
                    configModule? :: Null | Module;
                    ecosystemSrc? :: Null | (AttrSet -> Source);
                    defaultPkgs? :: Null | (AttrSet -> Pkgs);
                    moduleImports? :: Null | (Lib -> [Module]);
                    extraModuleImports? :: Null | (Lib -> [Module]);
                    excludedDefaultModuleImports? :: Null | (Lib -> [Module]);
                    tags? :: Null | [String];
                    extraTags? :: Null | [String];
                    excludedDefaultTags? :: Null | [String];
                    prefix? :: Null | [String];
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
                  prefix ? null,
                  ecosystemArgs ? null,
                }@args:
                configuration args;
              # A minimal configuration that is a top configuration, as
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
