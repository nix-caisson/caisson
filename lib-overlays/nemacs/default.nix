# SPDX-License-Identifier: MIT
#
# The nemacs integration: it owns the `nemacs` class, the class of the
# modules of nemacs. A nemacs configuration is an Emacs, written as
# nemacs modules (`bundles`, `init`, `packages`, `overrides`),
# evaluated per system, once for each system its parent evaluates its
# children for, on the package set selected for it.
#
# The integration needs no ecosystem source. The core module of nemacs
# is the module named `core` that the flake of nemacs registers for the
# class, and the evaluator is the module system on the composed
# library, with `pkgs` supplied as a module argument, as the
# `evalNemacs` of nemacs supplies it. The nemacs flake registers that
# module when the nemacs project is listed in the `projects` of mkLib.
# A nemacs configuration whose evaluation has no option `build.package`,
# because no core module of nemacs is registered for the class, is
# refused: its outputs and its checks fail with the refusal, and the
# configurations beside it evaluate.
#
# The output is `package`, the editor, the `config.build.package` of
# the evaluation. A configuration is published as
# `configurations.nemacs.<name>`: `package`, `activationPackage`,
# `profile`, `config` and `options`, where `activationPackage` holds the
# `activate` of the profile described next on its own, which checks for
# drift against the configurations above, and `profile` says where that
# profile is. nemacs defines no flake output, so caisson publishes the
# configuration under no other output attribute set. A top configuration is
# the evaluated configuration with the same `activationPackage` and
# `profile`.
#
# A nemacs configuration is kept in a separate Nix profile, the way a
# home-manager configuration keeps its generations
# (`lib.caisson.integrations.profileOf`): its output
# `activationPackage` holds `activate`, which points the profile at the
# editor, and `profile` says where the profile is. A NixOS, nix-darwin
# or system-manager configuration, a home-manager configuration, or a
# hjem configuration activates its child nemacs configurations
# each time it is activated itself, with the module
# `profile-activation` of its class, and `activate` switches the
# editor alone.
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
      context = "caisson.nemacs";

      evaluate =
        args:
        { lib, manifest }:
        let
          selection = lib.caisson.integrations;

          name = manifest.name or null;
          inherit (manifest) system;
          what =
            if name != null then
              "the nemacs configuration `${name}` for ${system}"
            else
              "this nemacs configuration for ${system}";

          pkgSets = selection.pkgSetsForSystem { inherit context what; } manifest system;
          pkgs = selection.pkgSetOf { inherit context what; } manifest pkgSets;

          registry = lib.caisson.modules.nemacs or { };
          frameworkModules = selection.frameworkModules "nemacs" registry;
          moduleImports = selection.moduleImportsOf "nemacs" { inherit lib manifest; } args;

          # The module that refuses the configuration when no core
          # module of nemacs is registered for the class. The core
          # module of nemacs declares `build.package`, the editor, and
          # the nemacs project registers it, so a composition that does
          # not list that project in `projects` evaluates the options of
          # caisson alone. The refusal is a definition of the check of
          # definitions, as `refusalModule` makes it, so the outputs and
          # the checks of the configuration fail with it and the
          # configurations beside it evaluate.
          coreRefusal = selection.caissonModule {
            key = "caisson.nemacs.core";
            file = "caisson-nemacs:core";
            module =
              { options, ... }:
              {
                _module.check = final.mkIf (!(options ? build && options.build ? package)) (
                  final.mkOverride 50 (throw ''
                    ${context}: ${what} has no option `build.package`: no core module of nemacs is
                    registered for the class nemacs. The core module of nemacs is the module that the
                    nemacs project registers for the class, and it declares `build.package`, the editor.
                    List the nemacs project in the `projects` of mkLib, as in
                    `projects = dependencies: { inherit (dependencies) caisson nemacs; };`.
                  '')
                );
              };
          };

          # The configuration's module: the module passed, else the
          # configuration registered under the configuration's name
          # (`configs/nemacs/<name>`).
          configModule = selection.configModuleOf {
            inherit lib name;
            integration = "nemacs";
            configModule = args.configModule or null;
          };

          # The modules of the composition: the module that supplies
          # `pkgs`, the framework module of the class, the modules
          # selected from the registry, which include the core module of
          # nemacs, and the configuration's module.
          moduleList = [
            (selection.caissonModule {
              key = "caisson.nemacs.pkgs";
              file = "caisson-nemacs:pkgs";
              module = {
                _module.args.pkgs = pkgs;
              };
            })
          ]
          ++ frameworkModules
          ++ moduleImports registry
          ++ (if configModule == null then [ ] else [ configModule ])
          ++ [ coreRefusal ];

          deferred = final.caisson.integrations.deferOptionCheck manifest evaluation;
          inherit (deferred) value;
          # The special arguments, and the module that refuses the
          # configuration where they name one caisson supplies.
          special = selection.ecosystemSpecialArgsOf {
            context = "caisson.nemacs";
          } { inherit lib; } args;
          evaluation = lib.evalModules (
            {
              class = "nemacs";
              specialArgs = special.value;
              modules = moduleList ++ special.modules;
            }
            // selection.ecosystemArgsBeside { } args
          );
          package = value.config.build.package;
          kept = selection.profileOf {
            inherit pkgs manifest package;
            kind = "nemacs";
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
          # What evalModules received, in that order: the module list,
          # or the modules that `ecosystemArgs` gives in its place.
          modules = final.caisson.integrations.evaluatedModulesOf { } args moduleList;
          outputs = {
            inherit package;
            inherit (kept) activationPackage standaloneActivationPackage profile;
          };
        };

      # A nemacs configuration is published as
      # `configurations.nemacs.<name>`.
      exportsTo = {
        value = manifest: {
          inherit (manifest.outputs) package profile;
          activationPackage = manifest.outputs.standaloneActivationPackage;
          inherit (manifest.value) config options;
        };
      };

      configuration =
        args:
        final.caisson.integrations.mkModuleConfiguration {
          selection = {
            class = "nemacs";
            inherit args;
          };
          type = "nemacs";
          # A nemacs configuration is evaluated per system: it has an
          # evaluation result for each system its parent evaluates its
          # children for.
          perSystem = true;
          defaultPkgs = args.defaultPkgs or null;
          inherit exportsTo;
          # A nemacs configuration is activated into its profile. Its
          # identity is its editor.
          activation = {
            identity = manifest: manifest.outputs.package.outPath;
            marker = manifest: "${manifest.outputs.profile.path}.marker.json";
          };
          # Each evaluation result of a nemacs configuration checks that
          # its activation package, which holds the editor and the
          # program that points the profile at it, builds. The `nemacs`
          # command of the flake of nemacs builds the same package.
          checks =
            { outputs, ... }:
            {
              activation = {
                derivation = outputs.activationPackage;
                category = "build";
                description = "the activation package of the nemacs configuration builds";
              };
            };
          evaluate = evaluate args;
        };

      integration = final.caisson.integrations.mkIntegration {
        name = "nemacs";
        class = "nemacs";
        # A nemacs configuration that is the top configuration, as a tool uses
        # it: the evaluation result, or the evaluation results by system
        # where the composition declares several systems.
        top = final.caisson.integrations.profileTopValue;
        /**
          Builds a nemacs configuration, an Emacs written as modules of
          the `nemacs` class.

          The result is a configuration, called with `{ name, parent }`.
          The configuration that declares it under
          `caisson.children.nemacs.<name>` finalizes it, and
          `mkTopConfiguration` finalizes it in a top configuration. The
          integration resolves no ecosystem source.

          # Inputs

          Takes an attribute set with these attributes:

          `configModule` (Null | Module; default `null`)

          : The configuration's module. When null, the configuration
            registered under its name in `configs/nemacs`. A
            configuration with nothing registered under its name is
            refused. A top configuration whose `mkLib` call passes no `name` is
            not refused when nothing is registered for the integration,
            and has no config module. Pass `configModule = { };` for
            none.

          `defaultPkgs` (Null | (AttrSet -> AttrSet); default `null`)

          : The package set selection for the configuration: a function
            that receives the package sets available where it is
            declared, by package config name, each for the system the
            configuration is evaluated for, and returns the set to run
            on. When null, the selection of the nearest configuration
            above applies, and the package set named `default` where
            none above selects.

          `moduleImports` (Null | (Lib -> [Module]); default `null`)

          : The selection from `lib.caisson.modules.nemacs`, as a
            function of the library that the configuration is evaluated
            with. It replaces the default selection, which is every
            entry named `default` followed by what the configurations
            above add.

          `extraModuleImports` (Null | (Lib -> [Module]); default `null`)

          : Modules added to the selection, whichever it is.

          `excludedDefaultModuleImports` (Null | (Lib -> [Module]); default `null`)

          : Registered modules removed from the default selection,
            matched by registry key, such as
            `lib: [ lib.caisson.modules.nemacs.<name> ]`. A module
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
            # (`lib.caisson.configs.nemacs.<name>`). A configuration
            # with nothing registered under its name is refused. A
            # top configuration whose `mkLib` call passes no `name` is not
            # refused when nothing is registered for the integration,
            # and has no config module. Pass `configModule = { };` for
            # none. Further
            # modules of the class are selected with `moduleImports`,
            # from the registry.
            configModule ? null,
            # The package set the configuration runs on: a function
            # that receives the package sets available where it is
            # declared, by package config name, each for the system the
            # configuration is evaluated for, and returns the set to run on. When
            # absent, the selection of the nearest configuration above,
            # and the set named `default` where none above selects.
            defaultPkgs ? null,
            # The selection over the nemacs class of the registry. It
            # replaces the default of the class, which is every entry
            # named `default` followed by what the configurations
            # above added.
            moduleImports ? null,
            # A selection added to that selection, whichever it is.
            extraModuleImports ? null,
            # Registered modules removed from the default selection of
            # the nemacs class, matched by registry key: a function of
            # the configuration's lib,
            # `lib: [ lib.caisson.modules.nemacs.<name> ]`. Naming a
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
          [`mkConfiguration`](lib.md#lib.caisson.nemacs.mkConfiguration)
          with `ecosystemArgs`, the arguments of the evaluator call,
          which is merged over the composed call last. Its
          `specialArgs` join the special argument that caisson
          supplies, `lib`, and may not use the name `lib`.

          # Inputs

          Takes an attribute set with the attributes of
          `mkConfiguration`, and `ecosystemArgs`:

          `configModule` (Null | Module; default `null`)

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

          : The arguments of the evaluator call, merged over the call
            that caisson composes.

          # Type

          ```
          mkConfigurationWithEcosystemArgs ::
            {
              configModule? :: Null | Module;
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
        nemacs =
          let
            prevNs = (prev.caisson or { }).nemacs or { };
          in
          prevNs
          // integration.namespace
          // {
            types = (prevNs.types or { }) // integration.namespace.types;
          };
      };
    };

}
