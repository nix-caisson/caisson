# SPDX-License-Identifier: MIT
#
# The nixos integration: it owns the `nixos` class and
# evaluates it with `nixos/lib/eval-config.nix` from a nixpkgs source
# tree, over the composed library. `compose` (in compose.nix) is the
# composition of the class, shared with any integration that evaluates
# the class another way.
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
      # The source of the NixOS module collection: `nixos/modules` and
      # `nixos/lib/eval-config.nix`, of the composition's `nixos` key.
      # The library the modules run on is the composed lib, from the
      # `nixpkgs-lib` key, and the package set is a package config,
      # from the `nixpkgs` key: three parts, each from a separate key.
      resolveEcosystemSrc = final.caisson.integrations.resolveEcosystemSrc ecosystem;
      ecosystemAccountOf = final.caisson.integrations.ecosystemAccountOf ecosystem;
      ecosystem = {
        name = "nixos";
        context = "caisson.nixos";
        # What the evaluators of the class use: eval-config and NixOS'
        # module list for nixos and a microvm guest, and the library of
        # NixOS for nixos-minimal.
        holds = [
          "nixos/lib/default.nix"
          "nixos/lib/eval-config.nix"
          "nixos/modules/module-list.nix"
        ];
      };

      composeNixos = import ./compose.nix;

      # What `nixosSystem` of the nixpkgs flake adds to a configuration
      # from the flake it is called from, here from `src`, the source
      # of the module collection, when that source is a flake: the
      # store path of the flake as `nixpkgs.flake.source`, which pins
      # `nixpkgs` in the flake registry and in `nix.nixPath`, and the
      # version suffix and revision the library of the flake carries
      # (lib/flake-version-info.nix of nixpkgs). Each is a default,
      # which a module of the configuration may replace. A source that
      # is not a flake gets none of them, as with eval-config.
      flakeSourceModule =
        src:
        let
          flake = final.caisson.integrations.flakeSourceOf src;
        in
        final.caisson.integrations.caissonModule {
          key = "caisson.nixos.flakeSource";
          file = "caisson-nixos:flakeSource";
          module =
            { lib, ... }:
            {
              _file = "caisson-nixos:flakeSource";
              config =
                if flake == null then
                  { }
                else
                  {
                    nixpkgs.flake.source = lib.mkDefault flake.outPath;
                    system.nixos.versionSuffix = lib.mkDefault ".${
                      builtins.substring 0 8 (flake.lastModifiedDate or "19700101")
                    }.${flake.shortRev or "dirty"}";
                    system.nixos.revision = lib.mkDefault (flake.rev or null);
                  };
            };
        };

      /**
        The class composition for the current evaluation of a NixOS
        configuration. It is built from what caisson supplies: the
        framework and selected modules, the config module, the package
        set module, the system, and the resolved nixpkgs source.

        Each entry point of `lib.caisson.nixos` calls it. An
        integration that evaluates the `nixos` class with another
        evaluator calls it too, so the evaluators cannot build different
        NixOS systems from the same arguments.

        It returns the module list, the special arguments, the system,
        the package sets, the composed library, the source, and
        `srcAccount`. `srcAccount` says how the source was resolved, and
        the manifest records it as `ecosystems.nixos`.

        # Inputs

        The first argument is an attribute set with these attributes:

        `context` (String; default `"caisson.nixos"`)

        : The integration, as `caisson.<namespace>`, that opens the
          refusals.

        `nixpkgsModule` (Bool; default `true`)

        : Whether the evaluation includes NixOS's nixpkgs module. With
          it, the package set is defined as `nixpkgs.pkgs`, and a
          configuration whose modules define the `nixpkgs` options
          that configure a package set is refused
          ([`nixpkgsOptionsRefusalModule`](lib-caisson-integrations.md#lib.caisson.integrations.nixpkgsOptionsRefusalModule)).
          With `false`, the package set is the `pkgs` module argument,
          for an evaluation without that module.

        `ecosystemSources` ([Path | String]; default `[ ]`)

        : The source trees of modules that the evaluator receives
          beside those of NixOS, such as microvm.nix for a microvm
          guest. Their definitions of the `nixpkgs` options are not
          refused, as those of the NixOS source tree are not.

        `integration` (String; default `"nixos"`)

        : The integration whose registered configurations the config
          module is found among by name, such as `"nixos-minimal"` for
          the minimal evaluator or `"microvm"` for a microvm guest.

        The second argument is an attribute set with these attributes:

        `lib` (Lib; _required_)

        : The library that the configuration is evaluated with.

        `manifest` (AttrSet; _required_)

        : The manifest of the evaluation for one system. The name, the
          system, and the package sets come from it.

        The third argument follows them:

        `args` (AttrSet)

        : The arguments of the entry point, such as `configModule`,
          `ecosystemSrc`, and `moduleImports`.

        # Type

        ```
        compose ::
          {
            context? :: String;
            nixpkgsModule? :: Bool;
            integration? :: String;
            ecosystemSources? :: [Path | String];
          }
          -> { lib :: Lib; manifest :: AttrSet; }
          -> AttrSet
          -> {
            lib :: Lib;
            modules :: [Module];
            specialArgs :: AttrSet;
            system :: String;
            pkgSets :: AttrSet;
            src :: Source;
            srcAccount :: AttrSet;
          }
        ```
      */
      compose =
        {
          context ? "caisson.nixos",
          nixpkgsModule ? true,
          integration ? "nixos",
          ecosystemSources ? [ ],
        }:
        given: args:
        let
          composed = composeNixos { inherit context nixpkgsModule integration; } given args;
          src = resolveEcosystemSrc {
            explicit = args.ecosystemSrc or null;
            inherit (given) manifest;
          };
        in
        composed
        // {
          inherit src;
          # An evaluation with NixOS' module list gets what
          # `nixosSystem` adds when the module collection comes from a
          # flake, and the refusal of the `nixpkgs` options that
          # configure a package set. The package set module defines
          # `nixpkgs.pkgs`, and `eval-config.nix` defines
          # `nixpkgs.system` from the system it is called with. Without
          # that list, the options are not declared.
          modules =
            composed.modules
            ++ (
              if nixpkgsModule then
                [
                  (flakeSourceModule src)
                  (final.caisson.integrations.nixpkgsOptionsRefusalModule {
                    inherit context;
                    class = "nixos";
                    inherit (composed) what;
                    inherit (given) manifest;
                    defined = [ "pkgs" ];
                    # caisson's `microvm-guest` module imports the guest
                    # module of microvm.nix from the source of the
                    # nearest caisson-microvm configuration.
                    sources = [
                      src
                    ]
                    ++ ecosystemSources
                    ++ (
                      if given.manifest ? nearest.caisson-microvm then
                        [ given.manifest.nearest.caisson-microvm.outputs.ecosystemSrc ]
                      else
                        [ ]
                    );
                  })
                ]
              else
                [ ]
            );
          # Where the module collection came from, as `src` was
          # resolved, which the manifest records as `ecosystems.nixos`.
          srcAccount = ecosystemAccountOf {
            explicit = args.ecosystemSrc or null;
            inherit (given) manifest;
          };
        };

      # The evaluator's call, on the lib and manifest the configuration is evaluated with: eval-config
      # over the composition, for the configuration's system.
      # `baseModules` is passed where the entry point names NixOS'
      # module list itself. `ecosystemArgs`, which only the pattern of
      # the `WithEcosystemArgs` variant admits, is merged over the call last.
      evaluate =
        { explicitBaseModules }:
        args: given:
        let
          common = compose { } given args;
          callArgs = {
            modules = common.modules;
            specialArgs = common.specialArgs;
            # `nixos/lib/eval-config.nix` of the nixpkgs source
            # defaults `lib` to `import ../../lib`, the library of the
            # source tree it lives in. Naming it makes the composed library
            # what the evaluation runs on: its `evalModules`, its
            # merging and its type checking, and the library the
            # result publishes as `.lib`.
            lib = common.lib;
            system = common.system;
          }
          // (
            if explicitBaseModules then
              { baseModules = import "${common.src}/nixos/modules/module-list.nix"; }
            else
              { }
          )
          // final.caisson.integrations.ecosystemArgsBeside { } args;
          deferred = final.caisson.integrations.deferOptionCheck given.manifest (
            import "${common.src}/nixos/lib/eval-config.nix" callArgs
          );
          inherit (deferred) value;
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
          # What eval-config received: NixOS' module list, then the
          # modules of the composition, or the modules that
          # `ecosystemArgs` gives in their place.
          modules = [
            (final.caisson.integrations.ecosystemUnit {
              key = "nixos";
              project = "nixpkgs";
              file = "nixos/modules/module-list.nix";
            })
          ]
          ++ final.caisson.integrations.evaluatedModulesOf { } args common.modules;
          # What `nixos-rebuild` builds from a configuration, each a
          # reference into `config.system.build`.
          outputs = {
            toplevel = value.config.system.build.toplevel;
            vm = value.config.system.build.vm;
            vmWithBootLoader = value.config.system.build.vmWithBootLoader;
            images = value.config.system.build.images;
          };
        };

      # A NixOS configuration is published as
      # `nixosConfigurations.<name>`, the evaluated configuration,
      # which is what `nixos-rebuild` evaluates.
      exportsTo = {
        value = manifest: manifest.value;
        upstream.attrset = "nixosConfigurations";
      };

      configuration =
        variant: args:
        final.caisson.integrations.mkModuleConfiguration {
          selection = {
            class = "nixos";
            inherit args;
          };
          type = "nixos";
          # A NixOS configuration is evaluated per system: it has an
          # evaluation result for each system its parent evaluates its
          # children for.
          perSystem = true;
          defaultPkgs = args.defaultPkgs or null;
          inherit exportsTo;
          # A NixOS configuration is activated on a computer; the
          # configurations with an activation nested in the NixOS
          # configuration check its marker.
          activation = final.caisson.integrations.systemConfigurationActivation;
          # Each evaluation result of a NixOS configuration checks that
          # its system closure builds, the closure `nixos-rebuild`
          # builds and switches to.
          checks =
            { outputs, ... }:
            {
              toplevel = {
                derivation = outputs.toplevel;
                category = "build";
                description = "the system closure of the NixOS configuration builds";
              };
            };
          evaluate = evaluate variant args;
        };

      integration = final.caisson.integrations.mkIntegration {
        name = "nixos";
        # A NixOS configuration that is the top configuration, as a tool uses it: the
        # evaluated configuration, which is what `nixos-rebuild --file`
        # evaluates and what a test or the REPL evaluates with no
        # configuration above it. Where the composition declares several
        # systems, it is the evaluated configurations by
        # system, and where it has none, the empty set: the evaluation
        # results are named as anything published is (`integrations.topValue`).
        # Its name is the name the composition declares on mkLib.
        top = final.caisson.integrations.topValue;
        class = "nixos";
        /**
          Builds a NixOS configuration, which describes a NixOS system.
          caisson evaluates it with NixOS's `eval-config.nix`, as
          `nixosSystem` does.

          `mkConfiguration` returns a configuration, called with
          `{ name, parent }`, built with
          [`lib.caisson.mkConfiguration`](lib-caisson.md#lib.caisson.mkConfiguration).
          A parent that declares it under `caisson.children.nixos.<name>`
          finalizes it, and `mkTopConfiguration` finalizes it in a
          top configuration. The nixpkgs source resolves under the `nixos` key
          (see [Ecosystem sources](../concepts/ecosystem-sources.md)).
          The evaluator is `nixos/lib/eval-config.nix` from that source,
          over the selected class modules and the config module. When
          `configModule` is null, the config module is the configuration
          registered under the configuration name,
          `lib.caisson.configs.nixos.<name>`. A configuration with
          nothing registered under its name is refused. A top configuration
          whose `mkLib` call passes no `name` is not refused when nothing
          is registered for the integration, and has no config module.

          When the source under the `nixos` key is a flake, as a flake
          input is, the configuration gets what `nixosSystem` in the
          nixpkgs flake adds from that flake. Each is a default that a
          module may replace:

          - `nixpkgs.flake.source`, the store path of the flake, which
            puts `nixpkgs` in the flake registry and
            `nixpkgs=flake:nixpkgs` in `nix.nixPath`;
          - the flake date and short revision in
            `system.nixos.versionSuffix`, so in the system version;
          - the flake revision as `system.nixos.revision`.

          A source that is not a flake, such as a tree that npins fetched
          or a path, gets none of these, as with `eval-config.nix` called
          directly. The configurations that other integrations evaluate
          with the NixOS module list get the same: a microvm guest and a
          node of a colmena, nixops4, or caisson-colmena configuration. A
          nixos-minimal configuration has no NixOS module list and gets
          none of them.

          A NixOS configuration is evaluated per system. A declared
          configuration has an evaluation result for each system that its
          parent evaluates its children for. In the top configuration, those are
          the `systems` given to `mkLib`. Each evaluation result is under
          the configuration name, below its system, in the manifest tree.
          There is an evaluation result for each system, even when there
          is a single system, and there is none when the parent evaluates
          its children for no system.

          - The `value` of an evaluation result is what the NixOS
            `eval-config.nix` returns.
          - Its `outputs` are `toplevel`, `vm`, `vmWithBootLoader`, and
            `images`, each a reference into `config.system.build`.
          - Its `outputs` also have `exports`, what the configuration
            exports to its parent.

          The package set comes from the composition, through the
          manifest. Each evaluation result runs on the package set that
          `defaultPkgs` selects from the package sets available for its
          system (see
          [`pkgSetOf`](lib-caisson-integrations.md#lib.caisson.integrations.pkgSetOf)).
          caisson defines it as `nixpkgs.pkgs`. A configuration whose
          modules define `nixpkgs.pkgs`, `nixpkgs.config`,
          `nixpkgs.overlays`, `nixpkgs.hostPlatform`,
          `nixpkgs.buildPlatform`, `nixpkgs.localSystem`,
          `nixpkgs.crossSystem`, or `nixpkgs.system` is refused, under
          `mkForce` too, with a message that names each option and the
          file that defines it
          ([`nixpkgsOptionsRefusalModule`](lib-caisson-integrations.md#lib.caisson.integrations.nixpkgsOptionsRefusalModule)).
          The modules of the nixpkgs source tree are not refused. The
          package config configures the package set. A module can also use the
          package set of any package config for that system, as
          `lib.caisson.nixpkgs.pkgSets.<name>.children.nixpkgs.<system>.value`.
          A module gets its configuration
          name as `lib.caisson.evalManifest.name`, and its system as
          `lib.caisson.evalManifest.system`.

          # Inputs

          Takes an attribute set with these attributes:

          `configModule` (Null | Module; default `null`)

          : The top-level module of the configuration. When it is null,
            the configuration registered under the configuration name.
            A configuration with nothing registered under its name is
            refused. A top configuration whose `mkLib` call passes no `name` is
            not refused when nothing is registered for the integration,
            and has no config module. Pass `configModule = { };` for
            none. Further
            modules of the class come from `moduleImports`.

          `ecosystemSrc` (Null | (AttrSet -> Source); default `null`)

          : The nixpkgs source tree: a function of the dependencies
            passed to `mkLib` that returns it, such as
            `dependencies: dependencies.nixpkgs`. When it is null, the
            source resolves from the composition under the `nixos` key.

          `defaultPkgs` (Null | (AttrSet -> Pkgs); default `null`)

          : The package set that the configuration runs on: a function
            that receives the package sets available for its system, by
            package config name, and returns the set to run on.
            `defaultPkgs = pkgSets: pkgSets.stable;` selects the set of
            the package config named `stable`. A configuration nested in
            this one runs on that set unless it or a configuration
            between them selects another. When it is null, the selection
            of the nearest configuration above applies, and the package
            set named `default` where none above selects.

          `moduleImports` (Null | (Lib -> [Module]); default `null`)

          : The selection over `lib.caisson.modules.nixos`, a function
            of the library that the configuration is evaluated with. It
            replaces the class's default selection, which is every entry
            named `default` followed by what the configurations above
            added.

          `extraModuleImports` (Null | (Lib -> [Module]); default `null`)

          : A selection added to that selection, whichever it is.

          `excludedDefaultModuleImports` (Null | (Lib -> [Module]); default `null`)

          : Registered modules removed from the class's default
            selection, matched by registry key, such as
            `lib: [ lib.caisson.modules.nixos.<name> ]`. Listing a module
            that the default selection does not contain is not an error.
            It removes nothing from `moduleImports`.

          `tags` (Null | [String]; default `null`)

          : The tags of the configuration, in place of its default tags.

          `extraTags` (Null | [String]; default `null`)

          : Tags added to the tags, whichever apply.

          `excludedDefaultTags` (Null | [String]; default `null`)

          : Tags removed from the default tags. It removes nothing from
            `tags`.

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
            caisson.children.nixos.laptop = lib.caisson.nixos.mkConfiguration {
              ecosystemSrc = dependencies: dependencies.nixpkgs-stable;
              defaultPkgs = pkgSets: pkgSets.stable;
            };
          }
          ```
        */
        mkConfiguration =
          {
            # The configuration's module. When absent, the configuration
            # registered under the configuration's name
            # (`lib.caisson.configs.nixos.<name>`). A configuration
            # with nothing registered under its name is refused. A
            # top configuration whose `mkLib` call passes no `name` is not
            # refused when nothing is registered for the integration,
            # and has no config module. Pass `configModule = { };` for
            # none. Further
            # modules of the class are selected with `moduleImports`,
            # from the registry. The base module list belongs to the
            # entry point: mkConfiguration and mkConfigurationFull
            # evaluate with NixOS' module list,
            # lib.caisson.nixos-minimal.mkConfiguration without it.
            configModule ? null,
            # The nixpkgs source tree: a function of the dependencies
            # passed to mkLib that returns it, `dependencies:
            # dependencies.nixpkgs`. When absent, resolved from the
            # composition's declarations.
            ecosystemSrc ? null,
            # The package set the configuration runs on: a function
            # that receives the package sets available where it is
            # declared, as an attribute set by package config name,
            # each for the system it is evaluated for, and returns the
            # set to run on. `defaultPkgs = pkgSets: pkgSets.stable;`
            # selects the set of the package config named `stable`.
            # A configuration nested in this NixOS configuration runs on
            # the selected set unless it or a configuration between them selects
            # another. When absent, the selection of the
            # nearest configuration above, and the set named `default`
            # where none above selects.
            defaultPkgs ? null,
            # The selection over the nixos class of the registry. It
            # replaces the default of the class, which is every entry
            # named `default` followed by what the configurations
            # above added.
            moduleImports ? null,
            # A selection added to that selection, whichever it is.
            extraModuleImports ? null,
            # Registered modules removed from the default selection of
            # the nixos class, matched by registry key: a function of
            # the configuration's lib,
            # `lib: [ lib.caisson.modules.nixos.<name> ]`. Naming a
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
          configuration { explicitBaseModules = false; } args;
        /**
          The variant of
          [`mkConfiguration`](lib.md#lib.caisson.nixos.mkConfiguration)
          that also takes `ecosystemArgs`, the arguments of the
          `eval-config.nix` call merged over the composed call last. The
          eval-config argument `baseModules` is one of the arguments it
          can set. Its `specialArgs` are added to `lib`, the special
          argument that caisson supplies. A special argument named `lib`
          is refused.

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
          configuration { explicitBaseModules = false; } args;
        extra = {
          /**
            [`mkConfiguration`](lib.md#lib.caisson.nixos.mkConfiguration),
            which also passes the nixpkgs `module-list.nix` to
            `eval-config.nix` as `baseModules`.

            # Inputs

            Takes the attribute set that `mkConfiguration` takes, with the
            same attributes:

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

            # Type

            ```
            mkConfigurationFull ::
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
          */
          mkConfigurationFull =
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
            }@args:
            configuration { explicitBaseModules = true; } args;
          # What an alt over this class uses: the composition, and
          # how a configuration of the class is published.
          inherit compose exportsTo;
        };
      };
    in
    {
      caisson = (prev.caisson or { }) // {
        nixos =
          let
            prevNs = (prev.caisson or { }).nixos or { };
          in
          prevNs
          // integration.namespace
          // {
            types = (prevNs.types or { }) // integration.namespace.types;
          };
      };
    };

}
