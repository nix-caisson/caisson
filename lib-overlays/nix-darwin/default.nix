# SPDX-License-Identifier: MIT
#
# The nix-darwin integration: it owns the `darwin` class and evaluates it
# with nix-darwin's `eval-config.nix`, over the composed library. A
# nix-darwin configuration describes a macOS system, evaluated per
# system, once for each system its parent evaluates its children for,
# as a NixOS configuration is, and published as
# `darwinConfigurations.<name>`, the value `darwin-rebuild` evaluates: the
# evaluated configuration with its `system` beside it.
#
# caisson evaluates it as nix-darwin's `darwinSystem` does: the
# configuration's modules with nix-darwin's module list, and the
# settings `darwinSystem` adds to them, `nixpkgs.source` from the
# nixpkgs the composition declares, no check of `NIX_PATH`, the store
# path of that nixpkgs as `nixpkgs.flake.source` where it is a flake, and
# the revision of the nix-darwin source in the version of the system
# where that source is a flake. The
# package set is the set caisson selects for the configuration, as for
# a NixOS configuration, handed to nix-darwin's `nixpkgs.pkgs`.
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
      context = "caisson.nix-darwin";

      resolveDarwinSrc = final.caisson.integrations.resolveEcosystemSrc darwinEcosystem;
      darwinAccountOf = final.caisson.integrations.ecosystemAccountOf darwinEcosystem;
      darwinEcosystem = {
        name = "nix-darwin";
        context = "caisson.nix-darwin";
        # The nix-darwin flake or source tree holds the evaluator at
        # `eval-config.nix`.
        holds = [ "eval-config.nix" ];
      };

      resolveNixpkgsSrc = final.caisson.integrations.resolveEcosystemSrc nixpkgsEcosystem;
      nixpkgsAccountOf = final.caisson.integrations.ecosystemAccountOf nixpkgsEcosystem;
      nixpkgsEcosystem = {
        name = "nixpkgs";
        context = "caisson.nix-darwin";
        # `ecosystemSrc` selects the nix-darwin source, so the nixpkgs
        # source comes from the composition alone.
        argument = null;
        # The nixpkgs tree, which nix-darwin's `nixpkgs.source` names.
        holds = [
          "default.nix"
          "lib/default.nix"
          "pkgs/top-level/default.nix"
        ];
      };

      # The evaluator's call, on the lib and manifest the configuration is evaluated with: eval-config
      # over the framework modules, the selection, the configuration's
      # module and the settings of `darwinSystem`, for the
      # configuration's system. `ecosystemArgs`, which only the pattern
      # of the `WithEcosystemArgs` variant admits, is merged over the call last.
      evaluate =
        args:
        { lib, manifest }:
        let
          selection = lib.caisson.integrations;
          src = resolveDarwinSrc {
            explicit = args.ecosystemSrc or null;
            inherit manifest;
          };
          nixpkgsSrc = resolveNixpkgsSrc { inherit manifest; };
          # The two sources, each where it is a flake, which is what
          # `darwinSystem` is called from.
          darwinFlake = selection.flakeSourceOf src;
          nixpkgsFlake = selection.flakeSourceOf nixpkgsSrc;

          name = manifest.name or null;
          inherit (manifest) system;
          what =
            if name != null then
              "the nix-darwin configuration `${name}` for ${system}"
            else
              "this nix-darwin configuration for ${system}";

          # The package sets available to the configuration, each for the
          # system it is evaluated for, and the set it runs on.
          pkgSets = selection.pkgSetsForSystem { inherit context what; } manifest system;
          pkgs = selection.pkgSetOf { inherit context what; } manifest pkgSets;

          registry = lib.caisson.modules.darwin or { };
          frameworkModules = selection.frameworkModules "darwin" registry;
          moduleImports = selection.moduleImportsOf "darwin" { inherit lib manifest; } args;

          # The configuration's module: the module passed, else the
          # configuration registered under the configuration's name
          # (`configs/nix-darwin/<name>`).
          configModule = selection.configModuleOf {
            inherit lib name;
            integration = "nix-darwin";
            configModule = args.configModule or null;
          };

          # What `darwinSystem` adds to the modules of a configuration,
          # with the package set caisson selects. The store path of
          # nixpkgs is `nixpkgs.flake.source` where nixpkgs is a flake,
          # and the revision of nix-darwin is in the version where
          # nix-darwin is a flake. Any other source leaves those
          # options to their defaults, as nix-darwin's `eval-config.nix`
          # does. The package set, and the platform, which is the system
          # the evaluation result is for, are at the priority of
          # `mkDefault`. nix-darwin builds
          # nothing from `nixpkgs.hostPlatform` when `nixpkgs.pkgs` is
          # set, and `nixpkgsRefusalModule` refuses a module of the
          # configuration that defines either.
          darwinSystemModule = selection.caissonModule {
            key = "caisson.darwin.pkgSet";
            file = "caisson-darwin:darwinSystem";
            module =
              { lib, ... }:
              {
                _file = "caisson-darwin:darwinSystem";
                config = lib.mkMerge [
                  {
                    nixpkgs.pkgs = lib.mkDefault pkgs;
                    nixpkgs.hostPlatform = lib.mkDefault system;
                    nixpkgs.source = lib.mkDefault nixpkgsSrc;
                    system.checks.verifyNixPath = lib.mkDefault false;
                  }
                  (lib.mkIf (nixpkgsFlake != null) {
                    nixpkgs.flake.source = lib.mkDefault nixpkgsFlake.outPath;
                  })
                  (lib.mkIf (darwinFlake != null) {
                    system.darwinVersionSuffix = ".${darwinFlake.shortRev or darwinFlake.dirtyShortRev or "dirty"}";
                    system.darwinRevision =
                      let
                        rev = darwinFlake.rev or darwinFlake.dirtyRev or null;
                      in
                      lib.mkIf (rev != null) rev;
                  })
                ];
              };
          };

          # The refusal of the `nixpkgs` options that configure a
          # package set, other than those `darwinSystemModule` defines.
          nixpkgsRefusalModule = selection.nixpkgsOptionsRefusalModule {
            inherit context what manifest;
            class = "darwin";
            defined = [
              "pkgs"
              "hostPlatform"
            ];
            sources = [ src ];
          };

          darwinModules =
            frameworkModules
            ++ moduleImports registry
            ++ (if configModule == null then [ ] else [ configModule ])
            ++ [
              darwinSystemModule
              nixpkgsRefusalModule
            ];

          deferred = final.caisson.integrations.deferOptionCheck manifest evaluation;
          inherit (deferred) value;
          # The special arguments, and the module that refuses the
          # configuration where they name one caisson supplies.
          special = selection.ecosystemSpecialArgsOf {
            context = "caisson.nix-darwin";
          } { inherit lib; } args;
          evaluation = import "${src}/eval-config.nix" (
            {
              inherit lib;
              modules = darwinModules ++ special.modules;
              # The composed library, which is what the modules receive
              # as `lib`.
              specialArgs = special.value;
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
          # Where nix-darwin came from, as `src` was resolved, and where
          # the nixpkgs of `nixpkgs.source` came from, as `nixpkgsSrc`
          # was resolved.
          ecosystems = {
            nix-darwin = darwinAccountOf {
              explicit = args.ecosystemSrc or null;
              inherit manifest;
            };
            nixpkgs = nixpkgsAccountOf { inherit manifest; };
          };
          # What eval-config received: the modules of the
          # composition, or the modules that `ecosystemArgs` gives in
          # their place, then nix-darwin's module list.
          modules = selection.evaluatedModulesOf { } args darwinModules ++ [
            (final.caisson.integrations.ecosystemUnit {
              key = "nix-darwin";
              project = "nix-darwin";
              file = "modules/module-list.nix";
            })
          ];
          # What `darwin-rebuild` builds: the closure of the system.
          outputs.toplevel = value.config.system.build.toplevel;
        };

      # A nix-darwin configuration is published as
      # `darwinConfigurations.<name>`, the evaluated configuration with
      # `system` beside `config`, which is what `darwin-rebuild` evaluates.
      exportsTo = {
        value = manifest: manifest.value;
        upstream.attrset = "darwinConfigurations";
      };

      configuration =
        args:
        final.caisson.integrations.mkModuleConfiguration {
          selection = {
            class = "darwin";
            inherit args;
          };
          type = "nix-darwin";
          # A nix-darwin configuration is evaluated per system: it has an
          # evaluation result for each system its parent evaluates its
          # children for.
          perSystem = true;
          defaultPkgs = args.defaultPkgs or null;
          inherit exportsTo;
          # A nix-darwin configuration is activated on a computer; the
          # configurations with an activation nested in the nix-darwin
          # configuration check its marker.
          activation = final.caisson.integrations.systemConfigurationActivation;
          # Each evaluation result of a nix-darwin configuration checks
          # that its system closure builds, the closure `darwin-rebuild`
          # builds and switches to.
          checks =
            { outputs, ... }:
            {
              toplevel = {
                derivation = outputs.toplevel;
                category = "build";
                description = "the system closure that `darwin-rebuild` builds for the nix-darwin configuration builds";
              };
            };
          evaluate = evaluate args;
        };

      integration = final.caisson.integrations.mkIntegration {
        name = "nix-darwin";
        class = "darwin";
        # A nix-darwin configuration that is the top configuration, as a tool uses it: the
        # evaluated configuration, or the evaluated configurations by
        # system where the composition declares several systems, as for NixOS.
        top = final.caisson.integrations.topValue;
        /**
          Builds a nix-darwin configuration, which describes the system
          on a macOS computer. caisson evaluates it with the
          `eval-config.nix` that nix-darwin provides, over the composed
          library, as `darwinSystem` calls it.

          `mkConfiguration` returns a configuration, called with
          `{ name, parent }`. A parent that declares it under
          `caisson.children.nix-darwin.<name>` finalizes it, and
          `mkTopConfiguration` finalizes it in a top configuration. When
          `configModule` is null, the config module is the configuration
          registered under the configuration name,
          `lib.caisson.configs.nix-darwin.<name>`. A configuration with
          nothing registered under its name is refused. A top configuration
          whose `mkLib` call passes no `name` is not refused when nothing
          is registered for the integration, and has no config module.

          Like a NixOS configuration, a nix-darwin configuration is
          evaluated per system, for each system that its parent evaluates
          its children for. It runs on the package set selected for it,
          which is `defaultPkgs`, else the selection of the nearest
          configuration above, else the package set named `default`.
          caisson passes that package set to `nixpkgs.pkgs`, and
          defaults `nixpkgs.hostPlatform` to the system of the
          evaluation result. A configuration whose modules define
          `nixpkgs.pkgs`, `nixpkgs.config`, `nixpkgs.overlays`,
          `nixpkgs.hostPlatform`, `nixpkgs.buildPlatform`, or
          `nixpkgs.system` is refused, under `mkForce` too, with a
          message that names each option and the file that defines it
          ([`nixpkgsOptionsRefusalModule`](lib-caisson-integrations.md#lib.caisson.integrations.nixpkgsOptionsRefusalModule)).
          The package config configures the package set.

          # Inputs

          Takes an attribute set with these attributes:

          `configModule` (Null | Module; default `null`)

          : The configuration's top-level module. When it is null,
            the configuration registered under the configuration name.
            A configuration with nothing registered under its name is
            refused. A top configuration whose `mkLib` call passes no `name` is
            not refused when nothing is registered for the integration,
            and has no config module. Pass `configModule = { };` for
            none. Further
            modules of the class come from `moduleImports`.

          `ecosystemSrc` (Null | (AttrSet -> Source); default `null`)

          : The nix-darwin flake or source tree: a function of the
            dependencies passed to `mkLib` that returns it, such as
            `dependencies: dependencies.nix-darwin`. When it is null, it
            is resolved from the composition under the name
            `nix-darwin`.

          `defaultPkgs` (Null | (AttrSet -> Pkgs); default `null`)

          : The package set that the configuration runs on: a function
            that receives the package sets available for its system, by
            package config name, and returns the set to run on. When it
            is null, the selection of the nearest configuration above
            applies, and the package set named `default` where none
            above selects.

          `moduleImports` (Null | (Lib -> [Module]); default `null`)

          : The selection over `lib.caisson.modules.darwin`, a function
            of the library that the configuration is evaluated with. It
            replaces the default selection, which is every entry named
            `default` followed by what the configurations above added.

          `extraModuleImports` (Null | (Lib -> [Module]); default `null`)

          : A selection added to that selection, whichever it is.

          `excludedDefaultModuleImports` (Null | (Lib -> [Module]); default `null`)

          : Registered modules removed from the default selection,
            matched by registry key, such as
            `lib: [ lib.caisson.modules.darwin.<name> ]`. A module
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
              ecosystemSrc? :: Null | (AttrSet -> Source);
              defaultPkgs? :: Null | (AttrSet -> Pkgs);
              moduleImports? :: Null | (Lib -> [Module]);
              extraModuleImports? :: Null | (Lib -> [Module]);
              excludedDefaultModuleImports? :: Null | (Lib -> [Module]);
              tags? :: Null | [String];
              extraTags? :: Null | [String];
              excludedDefaultTags? :: Null | [String];
            }
            -> Configuration
          ```

          # Examples

          ```nix
          {
            caisson.children.nix-darwin.macbook-1 =
              lib.caisson.nix-darwin.mkConfiguration { };
          }
          ```
        */
        mkConfiguration =
          {
            # The configuration's module. When absent, the configuration
            # registered under the configuration's name
            # (`lib.caisson.configs.nix-darwin.<name>`). A configuration
            # with nothing registered under its name is refused. A
            # top configuration whose `mkLib` call passes no `name` is not
            # refused when nothing is registered for the integration,
            # and has no config module. Pass `configModule = { };` for
            # none. Further
            # modules of the class are selected with `moduleImports`,
            # from the registry.
            configModule ? null,
            # The nix-darwin flake or source tree: a function of the
            # dependencies passed to mkLib that returns it,
            # `dependencies: dependencies.nix-darwin`. When absent,
            # resolved from the composition's declarations.
            ecosystemSrc ? null,
            # The package set the configuration runs on: a function
            # that receives the package sets available where it is
            # declared, by package config name, each for the system the
            # configuration is evaluated for, and returns the set to run on. When
            # absent, the selection of the nearest configuration above,
            # and the set named `default` where none above selects.
            defaultPkgs ? null,
            # The selection over the darwin class of the registry. It
            # replaces the default of the class, which is every entry
            # named `default` followed by what the configurations
            # above added.
            moduleImports ? null,
            # A selection added to that selection, whichever it is.
            extraModuleImports ? null,
            # Registered modules removed from the default selection of
            # the darwin class, matched by registry key: a function of
            # the configuration's lib,
            # `lib: [ lib.caisson.modules.darwin.<name> ]`. Naming a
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
          The variant of
          [`mkConfiguration`](lib.md#lib.caisson.nix-darwin.mkConfiguration)
          that also takes `ecosystemArgs`, the arguments of the
          `eval-config.nix` call merged over the composed call last
          (`modules`). Its `specialArgs` join the special argument that
          caisson supplies, `lib`. A special argument named `lib` is
          refused.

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

          `ecosystemArgs` (Null | AttrSet; default `null`)

          : Merged over the composed `eval-config.nix` call, last.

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
        nix-darwin =
          let
            prevNs = (prev.caisson or { }).nix-darwin or { };
          in
          prevNs
          // integration.namespace
          // {
            types = (prevNs.types or { }) // integration.namespace.types;
          };
      };
    };

}
