# SPDX-License-Identifier: MIT
#
# The home-manager-minimal integration, declared as an alt over the
# home-manager integration: home-manager's minimal module list, the
# necessary modules alone, over the `homeManager` class that
# integration owns. It carries constructors only: the class, its
# registration form and its composition belong to
# `lib.caisson.home-manager`. A configuration evaluated here imports
# the modules it uses itself, from the `modulesPath` special argument
# the integration supplies.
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
        final.caisson.home-manager
          or (throw "caisson.home-manager-minimal: this integration evaluates the homeManager class and needs the home-manager integration composed beside it.");

      # A configuration this alt integration makes is a configuration
      # of the integration that owns the class: it is declared under
      # `caisson.children.home-manager` and published where
      # home-manager configurations are.
      configuration = over.configuration {
        context = "lib.caisson.home-manager-minimal.mkConfiguration";
        minimal = true;
        integration = "home-manager-minimal";
      };
    in
    {
      caisson = (prev.caisson or { }) // {
        home-manager-minimal =
          let
            prevNs = (prev.caisson or { }).home-manager-minimal or { };
            integration = final.caisson.integrations.mkAltIntegration {
              name = "home-manager-minimal";
              inherit over;
              /**
                Builds a home-manager-minimal configuration, a home-manager
                configuration evaluated with home-manager's minimal
                module list, so it imports the modules it uses beyond
                that list from `modulesPath`.

                It takes the same arguments as
                [`lib.caisson.home-manager.mkConfiguration`](lib.md#lib.caisson.home-manager.mkConfiguration)
                and returns the same result. The configuration is a
                home-manager configuration: it is declared under
                `caisson.children.home-manager` and published under
                `homeConfigurations`. When `configModule` is null, the
                config module is the configuration registered under the
                configuration name,
                `lib.caisson.configs.home-manager-minimal.<name>`. A
                configuration with nothing registered under its name is
                refused. A caisson top whose `mkLib` call passes no
                `name` is not refused when nothing is registered for the
                integration, and has no config module.

                # Inputs

                Takes an attribute set with these attributes:

                `configModule` (Null | Module; default `null`)

                : As for `lib.caisson.home-manager.mkConfiguration`.

                `ecosystemSrc` (Null | (AttrSet -> Source); default `null`)

                : As for `lib.caisson.home-manager.mkConfiguration`.

                `defaultPkgs` (Null | (AttrSet -> Pkgs); default `null`)

                : As for `lib.caisson.home-manager.mkConfiguration`.

                `moduleImports` (Null | (Lib -> [Module]); default `null`)

                : As for `lib.caisson.home-manager.mkConfiguration`.

                `extraModuleImports` (Null | (Lib -> [Module]); default `null`)

                : As for `lib.caisson.home-manager.mkConfiguration`.

                `excludedDefaultModuleImports` (Null | (Lib -> [Module]); default `null`)

                : As for `lib.caisson.home-manager.mkConfiguration`.

                `tags` (Null | [String]; default `null`)

                : As for `lib.caisson.home-manager.mkConfiguration`.

                `extraTags` (Null | [String]; default `null`)

                : As for `lib.caisson.home-manager.mkConfiguration`.

                `excludedDefaultTags` (Null | [String]; default `null`)

                : As for `lib.caisson.home-manager.mkConfiguration`.

                `osConfig` (Null | AttrSet; default `null`)

                : As for `lib.caisson.home-manager.mkConfiguration`.

                `check` (Null | Bool; default `null`)

                : As for `lib.caisson.home-manager.mkConfiguration`.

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
                    osConfig? :: Null | AttrSet;
                    check? :: Null | Bool;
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
                  osConfig ? null,
                  check ? null,
                }@args:
                configuration args;
              /**
                The variant of
                [`mkConfiguration`](lib.md#lib.caisson.home-manager-minimal.mkConfiguration)
                that also takes `ecosystemArgs`, as
                [`lib.caisson.home-manager.mkConfigurationWithEcosystemArgs`](lib.md#lib.caisson.home-manager.mkConfigurationWithEcosystemArgs)
                takes it.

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

                `osConfig` (Null | AttrSet; default `null`)

                : As for `mkConfiguration`.

                `check` (Null | Bool; default `null`)

                : As for `mkConfiguration`.

                `ecosystemArgs` (Null | AttrSet; default `null`)

                : Merged over the composed evaluator call, last.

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
                    osConfig? :: Null | AttrSet;
                    check? :: Null | Bool;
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
                  osConfig ? null,
                  check ? null,
                  ecosystemArgs ? null,
                }@args:
                configuration args;
              # A minimal home-manager configuration that is a caisson top, as
              # `lib.caisson.home-manager.mkTopConfiguration` returns it.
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
