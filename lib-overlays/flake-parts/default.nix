# SPDX-License-Identifier: MIT
#
# The flake-parts integration: projecting a composition into
# flake outputs. It owns the `flake` class and evaluates it with
# flake-parts' `evalFlakeModule`, as `mkFlake` does. Beside the entry
# points it carries the export machinery (the core flake-parts
# module takes the manifest of the configuration, writes the `lib` and
# `modules` flake outputs from it, and defaults flake-parts' `systems`
# from the `systems` the composition declared), and the `flake-parts`
# library, copied into the composed library.
#
# flake-parts itself comes from the composition, resolved like every
# ecosystem (the explicit `ecosystemSrc`, the `flake-parts` that the
# `defaultEcosystemSrc` function of the mkLib call returns, the pinned
# source named `flake-parts` in the
# `dependencies` passed to mkLib), and is taken as a source: its lib.nix is
# imported with the composed library, so the module evaluation runs on
# the same library everything else in the composition does, and on no
# library flake-parts assembled for itself.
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

      resolveEcosystemSrc = final.caisson.integrations.resolveEcosystemSrc ecosystem;
      ecosystemAccountOf = final.caisson.integrations.ecosystemAccountOf ecosystem;
      ecosystem = {
        name = "flake-parts";
        context = "caisson.flake-parts";
        # The library of flake-parts, which `flakePartsOf` imports; the
        # extra modules `flakeModules` and `modules`, which the
        # integration imports; and the built-in modules `flake` and
        # `perSystem`, which every flake-parts configuration is written
        # against. A source without one of them is refused with a
        # message that names each file it lacks.
        holds = [
          "lib.nix"
          "modules/flake.nix"
          "modules/perSystem.nix"
          "extras/flakeModules.nix"
          "extras/modules.nix"
        ];
      };
      resolveOutPath = value: if builtins.isAttrs value && value ? outPath then value.outPath else value;

      # The modules of the directory `dir` of the flake-parts source
      # `root`, by name: each file `<name>.nix` in it, as the flake of
      # flake-parts lists them.
      modulesIn =
        root: dir:
        let
          path = root + "/${dir}";
          names = builtins.attrNames (
            final.filterAttrs (file: type: type == "regular" && final.hasSuffix ".nix" file) (
              builtins.readDir path
            )
          );
        in
        builtins.listToAttrs (
          builtins.map (file: {
            name = final.removeSuffix ".nix" file;
            value = path + "/${file}";
          }) names
        );

      # flake-parts instantiated over this composition from the
      # flake-parts source `src`: its lib.nix applied to the composed
      # library, with the modules of its `modules` directory as the
      # built-in modules and those of its `extras` directory as the
      # extra modules, as the flake of flake-parts applies it. What
      # comes out (`lib.evalFlakeModule`, `flakeModules`) is
      # flake-parts' machinery on caisson's library, with no second
      # nixpkgs lib inside it. The flake of flake-parts is not called,
      # so none of the module evaluations that build its outputs run.
      flakePartsOf =
        src:
        let
          root = resolveOutPath src;
          builtinModules = modulesIn root "modules";
          extraModules = modulesIn root "extras";
        in
        {
          lib = import (root + "/lib.nix") {
            lib = final;
            inherit builtinModules extraModules;
          };
          flakeModules = builtinModules // extraModules;
        };
      # The manifest the declared flake-parts is resolved from: the
      # lib manifest of this composed library.
      defaultManifest = final.caisson-core.libManifest or { };
      # The composition's declared flake-parts, instantiated per
      # composed library and shared by every configuration that passes
      # no `ecosystemSrc` while the composition declares one.
      flakePartsDefault = flakePartsOf (resolveEcosystemSrc {
        manifest = defaultManifest;
      });
      declaresFlakeParts =
        final.caisson-core.resolve {
          name = ecosystem.name;
          defaults = defaultManifest.defaultEcosystemSrc or { };
          dependencies = defaultManifest.dependencies or { };
        } != null;

      # The evaluator's call, on the lib the configuration is evaluated with:
      # the flake's `inputs` from the manifest's dependencies, the special
      # argument `lib` and the module location when the configuration is
      # named, beside the flake-parts it runs on and the module it
      # evaluates. `ecosystemArgs`, which only the pattern of the
      # `WithEcosystemArgs` variant admits, is merged over the call last.
      evaluate =
        args:
        { lib, manifest }:
        let
          selection = lib.caisson.integrations;

          # The flake-parts the configuration runs on, resolved from
          # the manifest of the configuration: a configuration that
          # selects a source with `ecosystemSrc` selects it from the
          # dependencies that manifest records. A configuration that
          # selects none runs on the declared flake-parts, and the
          # manifest resolves to the same source whenever the
          # composition declares one, since a dependency of the top
          # configuration wins over one a configuration adds.
          explicit = args.ecosystemSrc or null;
          flakeParts =
            if explicit == null && declaresFlakeParts then
              flakePartsDefault
            else
              flakePartsOf (resolveEcosystemSrc {
                inherit explicit manifest;
              });

          # The flake class of the registry, the same source every
          # adapter selects from, so modules arriving by any channel
          # (local registration, overlay contribution, consumed
          # project) are selectable here.
          registry = lib.caisson.modules.flake or { };

          # The framework module of the class.
          frameworkModules = selection.frameworkModules "flake" registry;

          moduleImports = selection.moduleImportsOf "flake" { inherit lib manifest; } args;

          # The name this configuration holds: the attribute its parent
          # declares it under, or, for a top configuration, the name the composition
          # declares on mkLib.
          name = manifest.name or null;

          # The configuration's module: the module passed, else the
          # configuration registered under the configuration's name
          # (`configs/flake-parts/<name>`).
          configModule = selection.configModuleOf {
            inherit lib name;
            integration = "flake-parts";
            configModule = args.configModule or null;
          };

          # Exported modules are keyed by flake-parts' moduleLocation,
          # which defaults to self.outPath, a rev-sensitive identity, so
          # consumers composing this flake's modules from two different
          # revs (e.g. directly and via a sibling whose lock is one bump
          # behind) collect two copies of the same option declarations
          # and fail with "option ... is already declared". The
          # configuration's name is rev-independent, so such copies
          # deduplicate. It comes from the manifest rather than the
          # module evaluation because moduleLocation is consumed before
          # that evaluation exists.
          # flake-parts' `inputs` are the dependencies the manifest of
          # the configuration records: the dependencies of the top
          # configuration, with those that this configuration or a configuration
          # it is nested in adds (`dependencies`), and `self`,
          # added below.
          callArgs =
            (if name != null then { moduleLocation = name; } else { })
            // {
              inputs = manifest.dependencies;
              specialArgs = special.value;
            }
            // selection.ecosystemArgsBeside { } args;

          # The special arguments, and the module that refuses the
          # configuration where they name one caisson supplies.
          special = selection.ecosystemSpecialArgsOf {
            context = "caisson.flake-parts";
          } { inherit lib; } args;

          # The package set `perSystem` runs on, its `pkgs`: the package
          # set selection that applies to the flake, applied to the package
          # sets of every package config for each system. Selecting a
          # package config that builds no set for a system fails with
          # a message that names it. A flake whose package configs
          # build no set for a system keeps the `pkgs` flake-parts
          # provides.
          pkgSetModule = selection.caissonModule {
            key = "caisson.flake.pkgSet";
            file = "caisson-flake-parts:pkgSet";
            module = {
              _file = "caisson-flake-parts:pkgSet";
              perSystem =
                { system, lib, ... }:
                let
                  messages = {
                    context = "caisson.flake-parts";
                    what = "the flake for ${system}";
                  };
                  anyBuilt = builtins.any (packageConfig: packageConfig.children.nixpkgs ? ${system}) (
                    builtins.attrValues (manifest.pkgSets or { })
                  );
                in
                {
                  _module.args.pkgs = lib.mkIf anyBuilt (
                    lib.mkDefault (
                      selection.pkgSetOf messages manifest (selection.pkgSetsForSystem messages manifest system)
                    )
                  );
                };
            };
          };

          # The modules of the composition: the framework module of the
          # class, the module that hands perSystem its package set, the
          # modules selected from the registry and the configuration's
          # module.
          compositionModules =
            frameworkModules
            ++ [ pkgSetModule ]
            ++ moduleImports registry
            ++ (if configModule == null then [ ] else [ configModule ])
            ++ special.modules;

          # `evalFlakeModule` takes a single module and imports the
          # built-in modules of flake-parts itself. The module holds the
          # extra modules `flakeModules` and `modules`, followed by the
          # modules of the composition.
          module = {
            imports = [
              flakeParts.flakeModules.flakeModules
              flakeParts.flakeModules.modules
            ]
            ++ compositionModules;
          };

          # flake-parts takes the flake's `self` from `inputs.self`, and
          # its modules take `self` and `self'` as arguments. The
          # integration ties that knot the way Nix does for a flake:
          # `self` is the outputs of the evaluation result with the root's source
          # info (out path, revision, last-modified) beside them, and
          # `self.inputs` the dependencies, without `self`, as Nix gives
          # them. A composition with no root names no source tree, so
          # its `self` has no out path. An `inputs` handed in through the
          # `WithEcosystemArgs` variant that carries a `self` is taken as
          # it is, and `self.inputs` is that `inputs` without its `self`.
          given = callArgs.inputs or { };
          root = manifest.root or null;
          # The root's source-info fields that name something: a flake's
          # `self` carries only the fields its source tree has, so an expression
          # `self.rev or …` gets a dirty source tree as Nix hands it over.
          # The source information is the fields of the root, less
          # `path`, the location of the tree, and `dirty`, which a
          # flake's `self` does not carry: a dirty flake's `self` has
          # `dirtyRev` in place of `rev`.
          sourceInfo =
            if root == null then
              { }
            else
              lib.filterAttrs (_: value: value != null) (
                builtins.removeAttrs root [
                  "path"
                  "dirty"
                ]
              );
          inputs = if given ? self then given else given // { inherit self; };
          self =
            outputs
            // sourceInfo
            // {
              _type = "flake";
              inputs = builtins.removeAttrs given [ "self" ];
              inherit outputs sourceInfo;
              outPath =
                if root == null then
                  throw ''
                    caisson.flake-parts: `self.outPath` was forced, but the
                    composition names no root. Pass `root` to mkLib
                    (`root = caisson.lib.caisson.roots.flake inputs ./.;` in a flake).
                  ''
                else
                  root.outPath;
            };

          # The result of `perSystem` for each system of `systems`
          # follows the check of the flake (modules/flake/core/perSystem.nix).
          deferred = final.caisson.integrations.deferOptionCheckFollowing manifest (
            config: builtins.map (system: config.allSystems.${system}) config.systems
          ) evaluation;
          evaluated = deferred.value;
          evaluation = flakeParts.lib.evalFlakeModule (callArgs // { inherit inputs; }) module;
          # What flake-parts' `mkFlake` returns from the evaluation.
          outputs = evaluated.config.processedFlake or evaluated.config.flake;
        in
        {
          inherit (deferred)
            value
            config
            options
            graph
            confirm
            ;
          # Where flake-parts came from, as `flakeParts` was resolved.
          ecosystems.flake-parts = ecosystemAccountOf {
            inherit explicit manifest;
          };
          # What `evalFlakeModule` received, element by element of the
          # module it was handed: the modules of flake-parts, its
          # built-in modules, and the two extra modules imported here,
          # as the single event of the flake-parts ecosystem, then each
          # of the modules
          # of the composition.
          modules = [
            (final.caisson.integrations.ecosystemUnit {
              key = "flake-parts";
              project = "flake-parts";
              file = null;
            })
          ]
          ++ compositionModules;
          outputs = {
            flake = outputs;
            # The names of the packages of the `packages` output, by
            # system, taken from the evaluation that does not check the
            # definitions (`deferOptionCheck`), which name the default
            # checks of the configuration.
            packageNames = builtins.mapAttrs (_: builtins.attrNames) (
              (deferred.config.processedFlake or deferred.config.flake).packages or { }
            );
          };
          # The checks the flake declares for each system of its
          # `systems`, as the core module of the flake class takes them
          # under `perSystem` (modules/flake/core/perSystem.nix).
          checkDeclarations = lib.genAttrs deferred.config.systems (
            system: deferred.config.allSystems.${system}.caisson.checkDeclarations
          );
        };

      configuration =
        args:
        final.caisson.integrations.mkModuleConfiguration {
          selection = {
            class = "flake";
            inherit args;
          };
          type = "flake-parts";
          defaultPkgs = args.defaultPkgs or null;
          # A flake-parts configuration checks that each package of its
          # `packages` output builds, for each system: the check of the
          # package `foo` is `foo-package`. `nix flake check` evaluates
          # the packages of a flake and builds none of them, so a
          # package that is published and never built is checked here.
          checks =
            { outputs, system, ... }:
            builtins.listToAttrs (
              builtins.map (name: {
                name = "${name}-package";
                value = {
                  derivation = outputs.flake.packages.${system}.${name};
                  category = "build";
                  description = "the package `${name}` of the flake builds";
                };
              }) (outputs.packageNames.${system} or [ ])
            );
          evaluate = evaluate args;
          dependencies = args.dependencies or null;
        };

      integration = final.caisson.integrations.mkIntegration {
        name = "flake-parts";
        class = "flake";
        # What a flake returns from `outputs`, and what a flakeless
        # top configuration that keeps flake-parts returns from `default.nix`:
        # the flake outputs of the configuration, finalized as a top
        # configuration is, under the
        # name the composition declares on mkLib.
        top = manifest: manifest.outputs.flake;
        /**
          Builds a flake-parts configuration, which evaluates flake-parts
          modules into flake outputs. A flake's top configuration is usually a
          flake-parts configuration.

          `mkConfiguration` returns a configuration, called with
          `{ name, parent }`, built with
          [`lib.caisson.mkConfiguration`](lib-caisson.md#lib.caisson.mkConfiguration).
          A parent that declares it under
          `caisson.children.flake-parts.<name>` finalizes it, and
          `mkTopConfiguration` finalizes it in a top configuration. The
          evaluator call is `evalFlakeModule` from flake-parts, over the
          library that the current evaluation runs on.

          The configuration manifest contains:

          - `value`, the evaluation result (`config`, `options`);
          - `outputs.flake`, what `mkFlake` from flake-parts returns
            from it;
          - `outputs.exports`, which is `caisson.exports`;
          - `children`, the child configurations.

          When `configModule` is null, the config module is the
          configuration registered under the configuration name,
          `lib.caisson.configs.flake-parts.<name>`. A configuration with
          nothing registered under its name is refused. A top configuration
          whose `mkLib` call passes no `name` is not refused when nothing
          is registered for the integration, and has no config module.

          The flake-parts `inputs` are the pinned `dependencies` from the
          manifest. The integration builds `self` as Nix does for a
          flake. `self` is the evaluation outputs, with the root's source
          info beside them, and with the dependencies as `self.inputs`.
          The source info is the root's fields less `path`, `dirty`, and
          every field that is null. So `self` and `self.sourceInfo`
          contain the source-info names that Nix gives the same flake's
          `self`. A composition with no root has no source tree, so its
          `self` has no source info. Reading that `self.outPath` is
          refused. The flake-parts `inputs` contain `self`, and
          `self.inputs` does not. So flake-parts modules receive `self`,
          `self'`, and `inputs` as they would under Nix flake evaluation.
          The configuration name sets `moduleLocation`, so the module
          system deduplicates an exported module across revisions.

          `moduleImports` selects from the `flake` class in
          `lib.caisson.modules`, the registry that each integration
          selects from. So a module can be selected whether it was
          registered locally, added by an overlay, or came from a listed
          project. flake-parts itself resolves as each ecosystem does:
          from `ecosystemSrc`, from the source that
          `defaultEcosystemSrc dependencies` returns for `flake-parts`,
          or from the pinned source named `flake-parts`. It is
          instantiated over the composed library.

          A flake-parts configuration declares its checks for each system
          in its `systems`, under `perSystem`. Each entry in `checks`
          there is a check in the `build` category, such as
          `checks.treefmt` from treefmt-nix. `caisson.checks` declares
          more checks and annotates the others, as in any configuration.
          The integration adds a default check for each package in the
          `packages` output. The check for the package `hello` is
          `hello-package`, in the `build` category, and it builds the
          package. `nix flake check` evaluates the flake packages and
          builds none of them. This check builds them. An entry in
          `checks` under such a check name is refused, and so is a
          `caisson.checks` entry with a `derivation`. The refusal comes
          when the checks are forced. The error names the entry and where
          it is defined. It also names the package whose check has that
          name. Give the entry another name.
          `caisson.checks.hello-package` without a `derivation` annotates
          the check for the package `hello`, and
          `caisson.checks.hello-package.enable = false` turns it off.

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

          `defaultPkgs` (Null | (AttrSet -> Pkgs); default `null`)

          : The package set that `perSystem` runs on, its `pkgs`: a
            function that receives the package sets available for each
            system, by package config name, and returns the set to run
            on. A configuration nested in the flake runs on it unless it
            or a configuration between them selects another. When it is
            null, the selection of the nearest configuration above
            applies, and the package set named `default` where none
            above selects.

          `ecosystemSrc` (Null | (AttrSet -> Source); default `null`)

          : The flake-parts flake or source tree: a function of the
            dependencies passed to `mkLib` that returns it, such as
            `dependencies: dependencies.flake-parts`. When it is null,
            the source resolves from the composition, as
            [Ecosystem sources](../concepts/ecosystem-sources.md)
            describes.

          `moduleImports` (Null | (Lib -> [Module]); default `null`)

          : The selection from the `flake` class in
            `lib.caisson.modules`, a function of the library that the
            configuration is evaluated with. It replaces the class's
            default selection, which is every entry named `default`
            followed by what the configurations above added.

          `extraModuleImports` (Null | (Lib -> [Module]); default `null`)

          : A selection added to that selection, whichever it is.

          `excludedDefaultModuleImports` (Null | (Lib -> [Module]); default `null`)

          : Registered modules removed from the class's default
            selection, matched by registry key, such as
            `lib: [ lib.caisson.modules.flake.<name> ]`. A module that
            the default does not contain is not an error. It removes
            nothing from `moduleImports`.

          `tags` (Null | [String]; default `null`)

          : The configuration's tags, in place of its default tags.

          `extraTags` (Null | [String]; default `null`)

          : Tags added to the tags, whichever apply.

          `excludedDefaultTags` (Null | [String]; default `null`)

          : Tags removed from the default tags. It removes nothing from
            `tags`.

          `dependencies` (Null | AttrSet; default `null`)

          : Pins added to the parent's pins, as a pin reader returns
            them, such as
            `lib.caisson.pins.flake-compat lib.caisson.evalDataDirs.flake-pins.dev-dependencies`.
            The flake-parts `inputs` contain both. So do the dependencies
            that the configurations nested in it resolve their ecosystem
            sources from. A name that the parent already pins keeps the
            parent's pin, and the manifest records the added pin under
            `shadowedDependencies.<name>`. A configuration that contains a
            flake's checks declares here the pins that only its checks
            need, so the top configuration's pins do not include them. The
            top configuration refuses a `dependencies` that is not null,
            because its pins are those passed to `mkLib` (see
            [Nested configurations](../concepts/nested-configurations.md)).

          # Type

          ```
          mkConfiguration ::
            {
              configModule? :: Null | Module;
              defaultPkgs? :: Null | (AttrSet -> Pkgs);
              ecosystemSrc? :: Null | (AttrSet -> Source);
              moduleImports? :: Null | (Lib -> [Module]);
              extraModuleImports? :: Null | (Lib -> [Module]);
              excludedDefaultModuleImports? :: Null | (Lib -> [Module]);
              tags? :: Null | [String];
              extraTags? :: Null | [String];
              excludedDefaultTags? :: Null | [String];
              dependencies? :: Null | AttrSet;
            }
            -> Configuration
          ```

          # Examples

          ```nix
          {
            caisson.children.flake-parts.checks =
              lib.caisson.flake-parts.mkConfiguration {
                dependencies =
                  lib.caisson.pins.flake-compat
                    lib.caisson.evalDataDirs.flake-pins.dev-dependencies;
              };
          }
          ```
        */
        mkConfiguration =
          {
            # The configuration's module. When absent, the configuration
            # registered under the configuration's name
            # (`lib.caisson.configs.flake-parts.<name>`). A configuration
            # with nothing registered under its name is refused. A
            # top configuration whose `mkLib` call passes no `name` is not
            # refused when nothing is registered for the integration,
            # and has no config module. Pass `configModule = { };` for
            # none. Further
            # modules of the class are selected with `moduleImports`,
            # from the registry.
            configModule ? null,
            # The package set perSystem runs on, its `pkgs`: a function
            # that receives the package sets available for each system,
            # as an attribute set by package config name, and returns
            # the set to run on. A configuration nested in the
            # flake runs on it unless it or a configuration between them
            # selects another. When absent, the selection of
            # the nearest configuration above, and the set named
            # `default` where none above selects.
            defaultPkgs ? null,
            # The flake-parts flake or source tree: a function of the
            # dependencies passed to mkLib that returns it,
            # `dependencies: dependencies.flake-parts`. When absent,
            # resolved from the composition's declarations.
            ecosystemSrc ? null,
            # The selection over the flake class of the registry. It
            # replaces the default of the class, which is every entry
            # named `default` followed by what the configurations
            # above added.
            moduleImports ? null,
            # A selection added to that selection, whichever it is.
            extraModuleImports ? null,
            # Registered modules removed from the default selection of
            # the flake class, matched by registry key: a function of
            # the configuration's lib,
            # `lib: [ lib.caisson.modules.flake.<name> ]`. Naming a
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
            # Pinned dependencies added to those of the parent
            # configuration, as a pin reader returns them:
            #
            #   dependencies =
            #     lib.caisson.pins.flake-compat
            #       lib.caisson.evalDataDirs.flake-pins.dev-dependencies;
            #
            # The flake's `inputs` are then both, for this configuration
            # and the configurations nested in it, and every integration
            # resolves the ecosystem sources of those configurations
            # from both. A name the configuration above already pins
            # keeps the dependency of that configuration, and the
            # manifest records the added dependency of that name as
            # shadowed. A configuration that holds the checks of a flake
            # declares the pins only its checks need here, so the pin
            # file of the top configuration, which every flake that uses the
            # top configuration locks, does not hold them. A top configuration
            # refuses it unless it is null, since mkLib takes the
            # dependencies of a top configuration.
            dependencies ? null,
          }@args:
          configuration args;
        /**
          The variant of
          [`mkConfiguration`](lib.md#lib.caisson.flake-parts.mkConfiguration)
          that also takes `ecosystemArgs`, the arguments of the
          `evalFlakeModule` call merged over the composed call last. Its
          `specialArgs` are merged with the special argument that caisson
          supplies, `lib`. A special argument named `lib` is refused.

          # Inputs

          Takes an attribute set with these attributes:

          `configModule` (Null | Module; default `null`)

          : As for `mkConfiguration`.

          `defaultPkgs` (Null | (AttrSet -> Pkgs); default `null`)

          : As for `mkConfiguration`.

          `ecosystemSrc` (Null | (AttrSet -> Source); default `null`)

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

          `dependencies` (Null | AttrSet; default `null`)

          : As for `mkConfiguration`.

          `ecosystemArgs` (Null | AttrSet; default `null`)

          : Merged over the composed `evalFlakeModule` call, last.

          # Type

          ```
          mkConfigurationWithEcosystemArgs ::
            {
              configModule? :: Null | Module;
              defaultPkgs? :: Null | (AttrSet -> Pkgs);
              ecosystemSrc? :: Null | (AttrSet -> Source);
              moduleImports? :: Null | (Lib -> [Module]);
              extraModuleImports? :: Null | (Lib -> [Module]);
              excludedDefaultModuleImports? :: Null | (Lib -> [Module]);
              tags? :: Null | [String];
              extraTags? :: Null | [String];
              excludedDefaultTags? :: Null | [String];
              dependencies? :: Null | AttrSet;
              ecosystemArgs? :: Null | AttrSet;
            }
            -> Configuration
          ```
        */
        mkConfigurationWithEcosystemArgs =
          {
            configModule ? null,
            defaultPkgs ? null,
            ecosystemSrc ? null,
            moduleImports ? null,
            extraModuleImports ? null,
            excludedDefaultModuleImports ? null,
            tags ? null,
            extraTags ? null,
            excludedDefaultTags ? null,
            dependencies ? null,
            ecosystemArgs ? null,
          }@args:
          configuration args;
      };

    in
    {

      caisson = (prev.caisson or { }) // {
        flake-parts =
          let
            prevNs = (prev.caisson or { }).flake-parts or { };
          in
          prevNs
          // integration.namespace
          // {
            types = (prevNs.types or { }) // integration.namespace.types;
          };
      };

      # The flake-parts library copied into the composed library,
      # from the composition's declared flake-parts; forced only when
      # used.
      flake-parts = (prev.flake-parts or { }) // flakePartsDefault.lib;

    };

}
