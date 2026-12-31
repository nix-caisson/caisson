# SPDX-License-Identifier: MIT
#
# The flake-parts integration: projecting a composition into
# flake outputs. It owns the `flake` class and evaluates it with
# flake-parts' `evalFlakeModule`, as `mkFlake` does. Beside the entry
# points it carries the export machinery (the core flake-parts
# module reads the manifest of the configuration, writes the `lib` and
# `modules` flake outputs from it, and defaults flake-parts' `systems`
# from the `systems` the composition declared), and the `flake-parts`
# library, copied into the composed library.
#
# flake-parts itself comes from the composition, resolved like every
# ecosystem (the explicit `ecosystemSrc`, the `flake-parts` that the
# `defaultEcosystemSrc` function of the mkLib call returns, the pinned
# source named `flake-parts` in the
# `dependencies` passed to mkLib), and is taken as a source: its flake.nix is
# called with the
# composed library standing in for its `nixpkgs-lib` input, so the
# module evaluation runs on the same library everything else in the
# composition does, and on no library flake-parts assembled for itself.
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
        # The flake of flake-parts, which `flakePartsOf` calls, and the
        # library its outputs are built from.
        holds = [
          "flake.nix"
          "lib.nix"
        ];
      };
      resolveOutPath = value: if builtins.isAttrs value && value ? outPath then value.outPath else value;

      # flake-parts instantiated over this composition from the
      # flake-parts source `src`: its flake.nix applied to the composed
      # library as `nixpkgs-lib`. What comes out (`lib.evalFlakeModule`,
      # `flakeModules`) is flake-parts' machinery on caisson's library,
      # with no second nixpkgs lib inside it.
      flakePartsOf =
        src:
        final.caisson.callFlake {
          src = resolveOutPath src;
          inputs.nixpkgs-lib = {
            lib = final;
          };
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
          # composition declares one, since a dependency of the caisson
          # top wins over one a configuration adds.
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
          # declares it under, or, at a caisson top, the name the composition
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
          # the configuration records: the dependencies of the caisson
          # top, with those that this configuration or a configuration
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
            context = "lib.caisson.flake-parts.mkConfigurationWithEcosystemArgs";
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
                    context = "lib.caisson.flake-parts.mkConfiguration";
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

          # `evalFlakeModule` takes a single module: flake-parts' core
          # modules followed by the modules of the composition.
          module = {
            imports = [
              flakeParts.flakeModules.flakeModules
              flakeParts.flakeModules.modules
            ]
            ++ compositionModules;
          };

          # flake-parts reads the flake's `self` from `inputs.self`, and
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
          # `self` carries only the fields its source tree has, so a reader of
          # `self.rev or …` sees a dirty source tree as Nix hands it over.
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
                    caisson.flake-parts.mkConfiguration: `self.outPath` was read, but the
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
          # module it was handed: the modules of flake-parts, its module
          # list and the two core modules imported here, as the single
          # event of the flake-parts ecosystem, then each of the modules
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
            # system, read from the evaluation that does not check the
            # definitions (`deferOptionCheck`), which name the default
            # checks of the configuration.
            packageNames = builtins.mapAttrs (_: builtins.attrNames) (
              (deferred.config.processedFlake or deferred.config.flake).packages or { }
            );
          };
          # The checks the flake declares for each system of its
          # `systems`, as the core module of the flake class reads them
          # under `perSystem` (modules/flake/core/perSystem.nix).
          checkDeclarations = lib.genAttrs deferred.config.systems (
            system: deferred.config.allSystems.${system}.caisson.checkDeclarations
          );
        };

      configuration =
        args:
        final.caisson.integrations.mkModuleConfiguration (
          {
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
          }
          # Passed only where the configuration is given them, since the
          # argument being present decides the fields of the manifest.
          // (if args ? dependencies then { inherit (args) dependencies; } else { })
        );

      integration = final.caisson.integrations.mkIntegration {
        name = "flake-parts";
        class = "flake";
        # What a flake returns from `outputs`, and what a flakeless
        # caisson top that keeps flake-parts returns from `default.nix`:
        # the flake outputs of the configuration, finalized as a caisson
        # top is, under the
        # name the composition declares on mkLib.
        top = manifest: manifest.outputs.flake;
        # What these return is a configuration, an attribute set that holds
        # the integration as `type` and is called as a function of
        # `{ name, parent }` through `__functor`: the parent that declares it under
        # `caisson.children.flake-parts.<name>` finalizes it, and
        # `mkTopConfiguration` finalizes it at a caisson top. What the
        # evaluator takes beyond these arguments comes from the
        # manifest: the flake's `inputs` (`self` among them) and its
        # `moduleLocation`, the name of the configuration.
        mkConfiguration =
          {
            # The configuration's module. When absent, the configuration
            # registered under the configuration's name
            # (`lib.caisson.configs.flake-parts.<name>`), if any. Further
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
            #   inherit
            #     (lib.caisson.pins.flake-compat
            #       lib.caisson.evalDataDirs.flake-pins.dev-dependencies
            #     )
            #     dependencies
            #     ;
            #
            # The flake's `inputs` are then both, for this configuration
            # and the configurations nested in it, and every integration
            # resolves the ecosystem sources of those configurations
            # from both. A name the configuration above already pins
            # keeps the dependency of that configuration, and the
            # manifest records the added dependency of that name as
            # shadowed. A configuration that holds the checks of a flake
            # declares the pins only its checks need here, so the pin
            # file of the caisson top, which every flake that uses the
            # caisson top locks, does not hold them. Refused at the
            # caisson top, whose dependencies are passed to mkLib.
            dependencies ? null,
          }@args:
          configuration args;
        # The same arguments and `ecosystemArgs`, the evaluator's
        # arguments merged over the composed call last. Its
        # `specialArgs` join the special argument caisson supplies,
        # `lib`, which it may not name.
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
      # read.
      flake-parts = (prev.flake-parts or { }) // flakePartsDefault.lib;

    };

}
