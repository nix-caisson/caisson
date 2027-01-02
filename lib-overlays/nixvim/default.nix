# SPDX-License-Identifier: MIT
#
# The nixvim integration: it owns the `nixvim` class, the class of
# nixvim's modules. A nixvim configuration is a Neovim, written as
# nixvim modules (`plugins.*`, `opts`, `keymaps`), evaluated per
# system, once for each system its parent evaluates its children for, on the package set selected for
# it.
#
# nixvim evaluates its modules with `evalNixvim`: `evalModules` over
# `modules/top-level`, on a library extended with nixvim's library
# overlay, which adds `lib.nixvim`. caisson makes the same evaluation
# on the composed library extended with that overlay, imported from
# `lib/overlay.nix` of the nixvim source tree, with `nixpkgs.pkgs` set
# to the selected package set. It does not evaluate the nixvim flake and
# leaves nixvim's `flake` option unset, as `evalNixvim` does outside a
# flake, so the nixpkgs and the other inputs that flake pins take no
# part in the evaluation.
#
# The output is `package`, the Neovim, `config.build.package`. A
# configuration is published as `nixvimConfigurations.<system>.<name>`,
# the evaluated configuration, under the output name the nixvim flake
# uses for nixvim configurations, with `activationPackage` and `profile`
# beside it, as a top configuration is.
#
# A nixvim configuration is kept in a separate Nix profile, as an nvf
# configuration is (`lib.caisson.integrations.profileOf`): its output
# `activationPackage` holds `activate`. The parent configuration, such
# as a home-manager configuration, activates it with the module
# `profile-activation` of its class. The published `activationPackage`
# is the standalone activation of the profile
# (`standaloneActivationPackage` of the outputs), which checks for drift
# against the configurations above first.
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
      context = "caisson.nixvim";

      resolveEcosystemSrc = final.caisson.integrations.resolveEcosystemSrc ecosystem;
      ecosystemAccountOf = final.caisson.integrations.ecosystemAccountOf ecosystem;
      ecosystem = {
        name = "nixvim";
        context = "caisson.nixvim";
        # The nixvim flake or source tree holds the library overlay at
        # `lib/overlay.nix` and the modules at `modules/top-level`.
        holds = [
          "lib/overlay.nix"
          "modules/top-level/default.nix"
        ];
      };

      # The tree of a source: its `outPath` for a flake. Only the tree
      # is used.
      pathOf = src: if builtins.isAttrs src then src.outPath else src;

      evaluate =
        args:
        { lib, manifest }:
        let
          selection = lib.caisson.integrations;
          src = pathOf (resolveEcosystemSrc {
            explicit = args.ecosystemSrc or null;
            inherit manifest;
          });

          name = manifest.name or null;
          inherit (manifest) system;
          what =
            if name != null then
              "the nixvim configuration `${name}` for ${system}"
            else
              "this nixvim configuration for ${system}";

          pkgSets = selection.pkgSetsForSystem { inherit context what; } manifest system;
          pkgs = selection.pkgSetOf { inherit context what; } manifest pkgSets;

          # The composed library extended with nixvim's library overlay,
          # from the source tree. `extend` extends the library of nixpkgs, so the
          # composed library is laid over it again, with the module
          # system of the extension, before the overlay.
          nixvimLib = lib.extend (
            self: super:
            lib
            // {
              inherit (super) modules types evalModules;
            }
            // import "${src}/lib/overlay.nix" self super
          );

          registry = lib.caisson.modules.nixvim or { };
          frameworkModules = selection.frameworkModules "nixvim" registry;
          moduleImports = selection.moduleImportsOf "nixvim" { inherit lib manifest; } args;

          # The configuration's module: the module passed, else the
          # configuration registered under the configuration's name
          # (`configs/nixvim/<name>`).
          configModule = selection.configModuleOf {
            inherit lib name;
            integration = "nixvim";
            configModule = args.configModule or null;
          };

          moduleList =
            frameworkModules
            ++ moduleImports registry
            ++ (if configModule == null then [ ] else [ configModule ])
            ++ [
              "${src}/modules/top-level"
              (selection.caissonModule {
                key = "caisson.nixvim.pkgSet";
                file = "caisson-nixvim:evalNixvim";
                module =
                  { lib, ... }:
                  {
                    _file = "caisson-nixvim:evalNixvim";
                    nixpkgs.pkgs = lib.mkDefault pkgs;
                  };
              })
              (selection.nixpkgsOptionsRefusalModule {
                inherit context what manifest;
                class = "nixvim";
                defined = [ "pkgs" ];
                sources = [ src ];
              })
            ];

          deferred = final.caisson.integrations.deferOptionCheck manifest evaluation;
          inherit (deferred) value;
          # The special arguments, and the module that refuses the
          # configuration where they name one caisson supplies.
          special =
            selection.ecosystemSpecialArgsOf
              {
                context = "caisson.nixvim";
              }
              {
                lib = nixvimLib;
                modulesPath = "${src}/modules";
              }
              args;
          evaluation = nixvimLib.evalModules (
            {
              class = "nixvim";
              specialArgs = special.value;
              modules = moduleList ++ special.modules;
            }
            // selection.ecosystemArgsBeside { } args
          );
          package = value.config.build.package;
          kept = selection.profileOf {
            inherit pkgs manifest package;
            kind = "nixvim";
            warn = value.config.caisson.drift.warn or true;
          };
        in
        {
          inherit (deferred)
            value
            config
            options
            graph
            confirm
            ;
          # Where nixvim came from, as `src` was resolved.
          ecosystems.nixvim = ecosystemAccountOf {
            explicit = args.ecosystemSrc or null;
            inherit manifest;
          };
          # What evalModules received: the framework module of the
          # class, the modules selected from the registry, the
          # configuration's module, the top-level module tree of nixvim,
          # recorded as a module of the nixvim source, the module
          # that sets `nixpkgs.pkgs`, and the refusal of the other
          # `nixpkgs` options, or the modules that `ecosystemArgs`
          # gives in their place.
          modules = final.caisson.integrations.inEcosystem {
            name = "nixvim";
            inherit src;
          } (selection.evaluatedModulesOf { } args moduleList);
          outputs = {
            inherit package;
            inherit (kept) activationPackage standaloneActivationPackage profile;
          };
        };

      # A nixvim configuration is published as
      # `nixvimConfigurations.<system>.<name>`, the evaluated
      # configuration, with the standalone activation of its profile as
      # `activationPackage` and the profile as `profile`.
      exportsTo = {
        upstream = {
          attrset = "nixvimConfigurations";
          bySystem = true;
        };
        value =
          manifest:
          manifest.value
          // {
            activationPackage = manifest.outputs.standaloneActivationPackage;
            inherit (manifest.outputs) profile;
          };
      };

      configuration =
        args:
        final.caisson.integrations.mkModuleConfiguration {
          selection = {
            class = "nixvim";
            inherit args;
          };
          type = "nixvim";
          # A nixvim configuration is evaluated per system: it has an
          # evaluation result for each system its parent evaluates its
          # children for.
          perSystem = true;
          defaultPkgs = args.defaultPkgs or null;
          inherit exportsTo;
          # A nixvim configuration is activated into its profile. Its
          # identity is its Neovim.
          activation = {
            identity = manifest: manifest.outputs.package.outPath;
            marker = manifest: "${manifest.outputs.profile.path}.marker.json";
          };
          # Each evaluation result of a nixvim configuration checks that
          # its activation package, which holds the Neovim and the
          # program that points the profile at it, builds.
          checks =
            { outputs, ... }:
            {
              activation = {
                derivation = outputs.activationPackage;
                category = "build";
                description = "the activation package of the nixvim configuration builds";
              };
            };
          evaluate = evaluate args;
        };

      integration = final.caisson.integrations.mkIntegration {
        name = "nixvim";
        class = "nixvim";
        # A nixvim configuration that is the top configuration, as a tool uses it: the
        # evaluation result, or the evaluation results by system where
        # the composition declares several systems.
        top = final.caisson.integrations.profileTopValue;
        /**
          Builds a nixvim configuration, a Neovim written as modules of
          the `nixvim` class.

          The result is a configuration, called with `{ name, parent }`.
          The configuration that declares it under
          `caisson.children.nixvim.<name>` finalizes it, and
          `mkTopConfiguration` finalizes it in a top configuration.

          caisson defines `nixpkgs.pkgs` as the package set that
          `defaultPkgs` selects. A configuration whose modules define
          `nixpkgs.pkgs`, `nixpkgs.config`, `nixpkgs.overlays`,
          `nixpkgs.hostPlatform`, or `nixpkgs.buildPlatform` is refused,
          under `mkForce` too, with a message that names each option and
          the file that defines it
          ([`nixpkgsOptionsRefusalModule`](lib-caisson-integrations.md#lib.caisson.integrations.nixpkgsOptionsRefusalModule)).
          The package config configures the package set.

          # Inputs

          Takes an attribute set with these attributes:

          `configModule` (Null | Module; default `null`)

          : The configuration's module. When null, the configuration
            registered under its name in `configs/nixvim`. A
            configuration with nothing registered under its name is
            refused. A top configuration whose `mkLib` call passes no `name` is
            not refused when nothing is registered for the integration,
            and has no config module. Pass `configModule = { };` for
            none.

          `ecosystemSrc` (Null | (AttrSet -> AttrSet); default `null`)

          : The nixvim flake or source tree, as a function of the
            dependencies passed to `mkLib`, such as
            `dependencies: dependencies.nixvim`. When null, it is
            resolved from the composition.

          `defaultPkgs` (Null | (AttrSet -> AttrSet); default `null`)

          : The package set selection for the configuration: a function
            that receives the package sets available where it is
            declared, by package config name, each for the system the
            configuration is evaluated for, and returns the set to run
            on. When null, the selection of the nearest configuration
            above applies, and the package set named `default` where
            none above selects.

          `moduleImports` (Null | (Lib -> [Module]); default `null`)

          : The selection from `lib.caisson.modules.nixvim`, as a
            function of the library that the configuration is evaluated
            with. It replaces the default selection, which is every
            entry named `default` followed by what the configurations
            above add.

          `extraModuleImports` (Null | (Lib -> [Module]); default `null`)

          : Modules added to the selection, whichever it is.

          `excludedDefaultModuleImports` (Null | (Lib -> [Module]); default `null`)

          : Registered modules removed from the default selection,
            matched by registry key, such as
            `lib: [ lib.caisson.modules.nixvim.<name> ]`. A module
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
            # The configuration's module. When absent, the configuration
            # registered under the configuration's name
            # (`lib.caisson.configs.nixvim.<name>`). A configuration
            # with nothing registered under its name is refused. A
            # top configuration whose `mkLib` call passes no `name` is not
            # refused when nothing is registered for the integration,
            # and has no config module. Pass `configModule = { };` for
            # none. Further
            # modules of the class are selected with `moduleImports`,
            # from the registry.
            configModule ? null,
            # The nixvim flake or source tree: a function of the
            # dependencies passed to mkLib that returns it,
            # `dependencies: dependencies.nixvim`. When absent,
            # resolved from the composition's declarations.
            ecosystemSrc ? null,
            # The package set the configuration runs on: a function
            # that receives the package sets available where it is
            # declared, by package config name, each for the system the
            # configuration is evaluated for, and returns the set to run on. When
            # absent, the selection of the nearest configuration above,
            # and the set named `default` where none above selects.
            defaultPkgs ? null,
            # The selection over the nixvim class of the registry. It
            # replaces the default of the class, which is every entry
            # named `default` followed by what the configurations
            # above added.
            moduleImports ? null,
            # A selection added to that selection, whichever it is.
            extraModuleImports ? null,
            # Registered modules removed from the default selection of
            # the nixvim class, matched by registry key: a function of
            # the configuration's lib,
            # `lib: [ lib.caisson.modules.nixvim.<name> ]`. Naming a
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
          [`mkConfiguration`](lib.md#lib.caisson.nixvim.mkConfiguration)
          with `ecosystemArgs`, which is merged over the `evalModules`
          call last. Its `specialArgs` join the special arguments that
          caisson supplies and may not reuse their names.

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

          : The arguments of the `evalModules` call, merged over the
            call that caisson composes.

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
        nixvim =
          let
            prevNs = (prev.caisson or { }).nixvim or { };
          in
          prevNs
          // integration.namespace
          // {
            types = (prevNs.types or { }) // integration.namespace.types;
          };
      };
    };

}
