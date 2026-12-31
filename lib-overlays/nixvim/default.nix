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
# beside it, as a caisson top is.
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
      context = "lib.caisson.nixvim.mkConfiguration";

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
      # is read.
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
                module = {
                  _file = "caisson-nixvim:evalNixvim";
                  nixpkgs.pkgs = pkgs;
                };
              })
            ];

          deferred = final.caisson.integrations.deferOptionCheck manifest evaluation;
          inherit (deferred) value;
          # The special arguments, and the module that refuses the
          # configuration where they name one caisson supplies.
          special =
            selection.ecosystemSpecialArgsOf
              {
                context = "lib.caisson.nixvim.mkConfigurationWithEcosystemArgs";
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
          # recorded as a module of the nixvim source, and the module
          # that sets `nixpkgs.pkgs`.
          modules = final.caisson.integrations.inEcosystem {
            name = "nixvim";
            inherit src;
          } moduleList;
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
        # A nixvim configuration that is a caisson top, as a tool reads it: the
        # evaluation result, or the evaluation results by system where
        # the composition declares several systems.
        top = final.caisson.integrations.profileTopValue;
        # What these return is a configuration, an attribute set that holds
        # the integration as `type` and is called as a function of
        # `{ name, parent }` through `__functor`: a parent that declares it under
        # `caisson.children.nixvim.<name>` finalizes it, and
        # `mkTopConfiguration` finalizes it at a caisson top.
        mkConfiguration =
          {
            # The configuration's module. When absent, the configuration
            # registered under the configuration's name
            # (`lib.caisson.configs.nixvim.<name>`), if any. Further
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
        # The same arguments and `ecosystemArgs`, the evaluator's
        # arguments merged over the composed call last. Its
        # `specialArgs` join the special arguments caisson supplies,
        # which it may not name.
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
