# SPDX-License-Identifier: MIT
#
# The nvf integration: it owns the `nvf` class, the class of nvf's
# modules. An nvf configuration is a Neovim, written as nvf modules
# (`vim.*`), evaluated per system, once for each system its parent evaluates its children for,
# on the package set selected for it.
#
# nvf evaluates its modules with `neovimConfiguration`, on nixpkgs'
# library extended with the library of nvf, `lib.nvim`. caisson evaluates the
# same modules, nvf's `modules/modules.nix`, with the special arguments
# `neovimConfiguration` passes (`self` and `inputs`, the nvf flake, and
# `modulesPath`), on the composed library extended with `lib.nvim`
# built from the same nvf source. So the integration needs the nvf
# flake, whose inputs nvf's modules use.
#
# The output is `neovim`, the wrapped Neovim, the `neovim` that
# `neovimConfiguration` returns. A configuration is published as
# `configurations.nvf.<name>`, in the shape `neovimConfiguration`
# returns, `neovim`, `config` and `options`, with `activationPackage` and
# `profile` beside them, as a top configuration is. nvf defines no flake
# output, so caisson publishes the configuration under no other output
# attribute set.
#
# An nvf configuration is kept in a separate Nix profile, the way a
# home-manager configuration keeps its generations
# (`lib.caisson.integrations.profileOf`): its output
# `activationPackage` holds `activate`, which points the profile at the
# Neovim, and `profile` says where the profile is. A NixOS, nix-darwin
# or system-manager configuration, a home-manager configuration, or a
# hjem configuration activates its child nvf
# configurations each time it is activated itself,
# with the module `profile-activation` of its class. The published
# `activationPackage` is the standalone activation of the profile
# (`standaloneActivationPackage` of the outputs), which checks for drift
# against the configurations above before it points the profile at the
# Neovim.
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
      context = "caisson.nvf";

      resolveEcosystemSrc = final.caisson.integrations.resolveEcosystemSrc ecosystem;
      ecosystemAccountOf = final.caisson.integrations.ecosystemAccountOf ecosystem;
      ecosystem = {
        name = "nvf";
        context = "caisson.nvf";
        # The nvf flake holds its library at `lib` and its modules at
        # `modules/modules.nix`, and carries the inputs its modules use.
        holds = [
          "modules/modules.nix"
          "lib/default.nix"
        ];
        publishes = [ [ "inputs" ] ];
      };

      evaluate =
        args:
        { lib, manifest }:
        let
          selection = lib.caisson.integrations;
          src = resolveEcosystemSrc {
            explicit = args.ecosystemSrc or null;
            inherit manifest;
          };
          # The inputs nvf's modules use, with the flake as `self`, as a
          # flake's `outputs` receives them.
          inputs = src.inputs // {
            self = src;
          };

          name = manifest.name or null;
          inherit (manifest) system;
          what =
            if name != null then
              "the nvf configuration `${name}` for ${system}"
            else
              "this nvf configuration for ${system}";

          pkgSets = selection.pkgSetsForSystem { inherit context what; } manifest system;
          pkgs = selection.pkgSetOf { inherit context what; } manifest pkgSets;

          # The composed library extended with the library of nvf, as
          # `lib/stdlib-extended.nix` of nvf extends the library of
          # nixpkgs. `extend` extends the library of nixpkgs, so the
          # composed library is laid over it again, with the module
          # system of the extension, as the home-manager integration lays
          # it for `lib.hm`.
          nvfLib = lib.extend (
            self: super:
            lib
            // {
              inherit (super) modules types evalModules;
              nvim = import "${src}/lib" {
                inherit inputs;
                self = src;
                lib = self;
              };
              literalExpression = super.literalExpression or super.literalExample;
            }
          );

          registry = lib.caisson.modules.nvf or { };
          frameworkModules = selection.frameworkModules "nvf" registry;
          moduleImports = selection.moduleImportsOf "nvf" { inherit lib manifest; } args;

          # The configuration's module: the module passed, else the
          # configuration registered under the configuration's name
          # (`configs/nvf/<name>`).
          configModule = selection.configModuleOf {
            inherit lib name;
            integration = "nvf";
            configModule = args.configModule or null;
          };

          # The modules of the composition: the modules selected from
          # the registry, the configuration's module and the framework
          # module of the class. The module list of nvf is imported
          # separately, below, and goes first.
          moduleList =
            frameworkModules
            ++ moduleImports registry
            ++ (if configModule == null then [ ] else [ configModule ]);

          nvfModuleList =
            import "${src}/modules/modules.nix" {
              inherit pkgs;
              lib = nvfLib;
            }
            ++ moduleList;

          deferred = final.caisson.integrations.deferOptionCheck manifest evaluation;
          inherit (deferred) value;
          # The special arguments, and the module that refuses the
          # configuration where they name one caisson supplies.
          special =
            selection.ecosystemSpecialArgsOf
              {
                context = "caisson.nvf";
              }
              {
                inherit inputs;
                self = src;
                modulesPath = toString "${src}/modules";
                lib = nvfLib;
              }
              args;
          evaluation = nvfLib.evalModules (
            {
              class = "nvf";
              specialArgs = special.value;
              modules = nvfModuleList ++ special.modules;
            }
            // selection.ecosystemArgsBeside { } args
          );
          neovim = value.config.vim.build.finalPackage;
          kept = selection.profileOf {
            inherit pkgs manifest;
            kind = "nvf";
            package = neovim;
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
          # Where nvf came from, as `src` was resolved.
          ecosystems.nvf = ecosystemAccountOf {
            explicit = args.ecosystemSrc or null;
            inherit manifest;
          };
          # What evalModules received: nvf's module list, then the
          # modules of the composition, or the modules that
          # `ecosystemArgs` gives in place of both.
          modules = selection.evaluatedModulesOf { } args (
            [
              (final.caisson.integrations.ecosystemUnit {
                key = "nvf";
                project = "nvf";
                file = "modules/modules.nix";
              })
            ]
            ++ moduleList
          );
          outputs = {
            inherit neovim;
            inherit (kept) activationPackage standaloneActivationPackage profile;
          };
        };

      # An nvf configuration is published as
      # `configurations.nvf.<name>`, in the shape
      # `neovimConfiguration` returns, with the standalone activation of
      # its profile as `activationPackage` and the profile as `profile`.
      exportsTo = {
        value = manifest: {
          inherit (manifest.outputs) neovim profile;
          inherit (manifest.value) config options;
          activationPackage = manifest.outputs.standaloneActivationPackage;
        };
      };

      configuration =
        args:
        final.caisson.integrations.mkModuleConfiguration {
          selection = {
            class = "nvf";
            inherit args;
          };
          type = "nvf";
          # An nvf configuration is evaluated per system: it has an
          # evaluation result for each system its parent evaluates its
          # children for.
          perSystem = true;
          defaultPkgs = args.defaultPkgs or null;
          inherit exportsTo;
          # An nvf configuration is activated into its profile. Its
          # identity is its Neovim.
          activation = {
            identity = manifest: manifest.outputs.neovim.outPath;
            marker = manifest: "${manifest.outputs.profile.path}.marker.json";
          };
          # Each evaluation result of an nvf configuration checks that
          # its activation package, which holds the Neovim and the
          # program that points the profile at it, builds.
          checks =
            { outputs, ... }:
            {
              activation = {
                derivation = outputs.activationPackage;
                category = "build";
                description = "the activation package of the nvf configuration builds";
              };
            };
          evaluate = evaluate args;
        };

      integration = final.caisson.integrations.mkIntegration {
        name = "nvf";
        class = "nvf";
        # An nvf configuration that is the top configuration, as a tool uses it: the
        # evaluation result, or the evaluation results by system where
        # the composition declares several systems.
        top = final.caisson.integrations.profileTopValue;
        /**
          Builds an nvf configuration, a Neovim written as modules of
          the `nvf` class.

          The result is a configuration, called with `{ name, parent }`.
          The configuration that declares it under
          `caisson.children.nvf.<name>` finalizes it, and
          `mkTopConfiguration` finalizes it in a top configuration.

          # Inputs

          Takes an attribute set with these attributes:

          `configModule` (Null | Module; default `null`)

          : The configuration's module. When null, the configuration
            registered under its name in `configs/nvf`. A configuration
            with nothing registered under its name is refused. A top
            configuration whose `mkLib` call passes no `name` is not refused when
            nothing is registered for the integration, and has no config
            module. Pass `configModule = { };` for none.

          `ecosystemSrc` (Null | (AttrSet -> AttrSet); default `null`)

          : The nvf flake, as a function of the dependencies passed to
            `mkLib`, such as `dependencies: dependencies.nvf`. When
            null, it is resolved from the composition.

          `defaultPkgs` (Null | (AttrSet -> AttrSet); default `null`)

          : The package set selection for the configuration: a function
            that receives the package sets available where it is
            declared, by package config name, each for the system the
            configuration is evaluated for, and returns the set to run
            on. When null, the selection of the nearest configuration
            above applies, and the package set named `default` where
            none above selects.

          `moduleImports` (Null | (Lib -> [Module]); default `null`)

          : The selection from `lib.caisson.modules.nvf`, as a
            function of the library that the configuration is evaluated
            with. It replaces the default selection, which is every
            entry named `default` followed by what the configurations
            above add.

          `extraModuleImports` (Null | (Lib -> [Module]); default `null`)

          : Modules added to the selection, whichever it is.

          `excludedDefaultModuleImports` (Null | (Lib -> [Module]); default `null`)

          : Registered modules removed from the default selection,
            matched by registry key, such as
            `lib: [ lib.caisson.modules.nvf.<name> ]`. A module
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
            # (`lib.caisson.configs.nvf.<name>`). A configuration with
            # nothing registered under its name is refused. A top configuration
            # whose `mkLib` call passes no `name` is not refused when
            # nothing is registered for the integration, and has no
            # config module. Pass `configModule = { };` for none.
            # Further modules
            # of the class are selected with `moduleImports`, from the
            # registry.
            configModule ? null,
            # The nvf flake: a function of the dependencies passed to
            # mkLib that returns it, `dependencies: dependencies.nvf`.
            # When absent, resolved from the composition's declarations.
            ecosystemSrc ? null,
            # The package set the configuration runs on: a function
            # that receives the package sets available where it is
            # declared, by package config name, each for the system the
            # configuration is evaluated for, and returns the set to run on. When
            # absent, the selection of the nearest configuration above,
            # and the set named `default` where none above selects.
            defaultPkgs ? null,
            # The selection over the nvf class of the registry. It
            # replaces the default of the class, which is every entry
            # named `default` followed by what the configurations
            # above added.
            moduleImports ? null,
            # A selection added to that selection, whichever it is.
            extraModuleImports ? null,
            # Registered modules removed from the default selection of
            # the nvf class, matched by registry key: a function of the
            # configuration's lib,
            # `lib: [ lib.caisson.modules.nvf.<name> ]`. Naming a module
            # the default does not hold is not an error. It does not remove
            # a module beside `moduleImports`.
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
          [`mkConfiguration`](lib.md#lib.caisson.nvf.mkConfiguration)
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
        nvf =
          let
            prevNs = (prev.caisson or { }).nvf or { };
          in
          prevNs
          // integration.namespace
          // {
            types = (prevNs.types or { }) // integration.namespace.types;
          };
      };
    };

}
