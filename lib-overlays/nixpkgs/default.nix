# SPDX-License-Identifier: MIT
#
# The nixpkgs integration: it owns the `nixpkgsConfig` class, the
# class nixpkgs evaluates `pkgs/top-level/config.nix` under,
# and builds package sets from package configs.
#
# A package config is declared in mkLib's `pkgSets` as a
# `lib.caisson.nixpkgs.mkConfiguration` call, which returns a
# configuration, an attribute set that holds the integration as `type`
# and is called as a function of `{ name, parent }` through
# `__functor`: mkLib calls it with its key in `pkgSets`
# (`stable` for `pkgSets.stable`) and its parent manifest. That call evaluates the config module over upstream's
# `config.nix`, with caisson's options under `caisson.nixpkgs`, and
# builds a package set per system in `caisson.nixpkgs.systems` as the
# config's children. `pkgs/top-level/default.nix` of the nixpkgs tree
# builds each set, with stdenv stages that caisson boots on the composed
# lib with `pkgsManifest` filled in, so `pkgs.lib` carries the set's
# manifest.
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

  overlay = (
    final: prev:
    let
      prevNs = (prev.caisson or { }).nixpkgs or { };
      selection = final.caisson.integrations;

      resolveEcosystemSrc = selection.resolveEcosystemSrc ecosystem;
      ecosystemAccountOf = selection.ecosystemAccountOf ecosystem;
      ecosystem = {
        name = "nixpkgs";
        context = "caisson.nixpkgs";
        # What a package set is built from: the library of the tree,
        # the instantiation of nixpkgs, the stages of the package set,
        # the stdenv bootstrap, and the options of its config.
        holds = [
          "lib/default.nix"
          "pkgs/top-level/default.nix"
          "pkgs/top-level/stage.nix"
          "pkgs/top-level/config.nix"
          "pkgs/stdenv/booter.nix"
          "pkgs/stdenv/default.nix"
        ];
      };

      # The default package overlay selection of the lib manifest
      # `parent`: every entry named `default`, the entry this
      # composition registers and those the projects it lists
      # contribute (`<project>/default`), as for lib overlays and
      # modules.
      defaultPkgOverlays = namedPkgOverlays "default";

      # The package overlays every set of a package config applies
      # before its selection, whatever the selection: every entry named
      # `core`, as for lib overlays and modules.
      corePkgOverlays = namedPkgOverlays "core";

      # The entries named `name` in the package overlay registry of the
      # lib manifest `parent`, in the order of their keys. Their keys
      # are those that caisson-core's `namedKeys` gives, so an entry that
      # a listed project re-exports from a project it lists, such as
      # `<project>/<other>/default`, is not among them.
      namedPkgOverlays =
        name: parent:
        let
          keys = final.caisson-core.namedKeys parent name;
        in
        builtins.attrValues (
          final.filterAttrs (key: _: builtins.elem key keys) (parent.pkgOverlays or { })
        );

      # nixpkgs' library holds two kinds of library. The general
      # utilities and the module system serve every evaluation, and the
      # composition supplies them from the `nixpkgs-lib` key. The
      # package-set libraries describe and build packages: the platform
      # model, the package metadata and its tables, the `callPackage`
      # machinery, the fetchers and version comparison. The packages of
      # a set are written against the package-set libraries of the
      # revision of the set, so a package set's lib takes them from the
      # source of the set.
      #
      # `packageSetLibraries` are sublibraries whose functions nixpkgs
      # also publishes at the top level of its library. `packageSetData`
      # are tables taken whole. `generalLibraries` are the general
      # sublibraries. A top-level name that belongs to a package-set
      # library and to a general library stays with the general
      # library: `compareVersions` is one, defined in `versions` and in
      # `strings` as the same builtin.
      packageSetLibraries = [
        "systems"
        "meta"
        "customisation"
        "derivations"
        "fetchers"
        "versions"
      ];
      packageSetData = [
        "licenses"
        "sourceTypes"
        "maintainers"
        "teams"
        "platforms"
      ];
      generalLibraries = [
        "trivial"
        "fixedPoints"
        "attrsets"
        "lists"
        "strings"
        "stringsWithDeps"
        "modules"
        "options"
        "types"
        "cli"
        "gvariant"
        "generators"
        "asserts"
        "debug"
        "services"
        "path"
        "filesystem"
        "fileset"
        "sources"
        "kernel"
        "network"
        "flakes"
      ];

      # The lib a package set at `src` runs on: `base`, the composed lib
      # with the set's manifest, with the package-set libraries of the
      # library at `src`. The top-level names taken are the
      # package-set libraries, the tables, and every top-level name of
      # the library at `src` that is also a function of a package-set
      # library and of no general library, which is how nixpkgs
      # publishes `callPackageWith`,
      # `getExe` and the rest. Each value is the value at `src`, and a
      # function taken from there runs on the fixpoint of the library at
      # `src`. The lib is an attribute merge over `base`: nixpkgs hands
      # it to the packages as `pkgs.lib` and builds no fixpoint over it.
      packageSetLib =
        src: base:
        let
          sourceLib = builtins.import "${src}/lib";
        in
        base
        // builtins.listToAttrs (
          builtins.map (name: {
            inherit name;
            value = sourceLib.${name};
          }) (packageSetNames src)
        );

      # The top-level names of the library at `src` that the lib of a
      # package set takes from there, in the order `packageSetLib` takes
      # them: the package-set libraries, the tables, then the top-level
      # names of the functions of the package-set libraries.
      packageSetNames =
        src:
        let
          sourceLib = builtins.import "${src}/lib";
          present = builtins.filter (name: sourceLib ? ${name});
          libraries = present packageSetLibraries;
          general = present generalLibraries;
          memberOf = group: name: builtins.any (library: sourceLib.${library} ? ${name}) group;
          reExports = builtins.filter (
            name: !(builtins.elem name libraries) && memberOf libraries name && !(memberOf general name)
          ) (builtins.attrNames sourceLib);
        in
        libraries ++ present packageSetData ++ reExports;

      # The package set of nixpkgs at `src`, built by
      # `pkgs/top-level/default.nix` of `src` from arguments caisson has
      # already resolved: `lib` is the composed lib the stages and
      # `stage.nix` run on, and `config` the evaluated config.
      # `pkgs/top-level/default.nix` checks the arguments, elaborates
      # the systems, boots the stdenv stages, and removes the attribute
      # paths the config disallows, as `import nixpkgs` does at the
      # revision of `src`. caisson passes the stdenv stages as
      # `stdenvStages`: they are booted on `lib` and the evaluated
      # config, and each stage that `stage.nix` builds runs on `lib` and
      # the `nixpkgsFun` below. `nixpkgsFun`, which upstream's variants
      # and `appendOverlays` call to build a set with other arguments,
      # re-enters here; a call that passes a `config` has it evaluated
      # over `config.nix` the way upstream evaluates it, and every other
      # call keeps the evaluated config.
      #
      # `pkgs/top-level/default.nix` evaluates its `config` argument
      # over `config.nix` again. It gets the values of the evaluated
      # config, each at a priority above the definitions `config.nix`
      # makes, so the evaluation gives the same values. Its `warnings`
      # and `assertions` are empty: `checkedConfig` has applied them.
      instantiate =
        src: args:
        let
          inherit (args) lib config;
          nixpkgsFun =
            newArgs:
            instantiate src (
              args
              // newArgs
              // (if newArgs ? config then { config = evaluateConfig src lib newArgs.config; } else { })
            );
          stdenvStages = args.stdenvStages or (import "${src}/pkgs/stdenv");
          # A stage the booter builds with `stage.nix` gets `lib` and
          # `nixpkgsFun` among its arguments, which take precedence over
          # those of upstream. A raw stage is not built with `stage.nix`.
          onLib =
            stage: prevStage:
            let
              stageArgs = stage prevStage;
            in
            if stageArgs.__raw or false then stageArgs else stageArgs // { inherit lib nixpkgsFun; };
          settledConfig = lib.mkForce (
            builtins.removeAttrs config [
              "_module"
              "_undeclared"
            ]
            // lib.optionalAttrs (config ? warnings) { warnings = [ ]; }
            // lib.optionalAttrs (config ? assertions) { assertions = [ ]; }
          );
        in
        import "${src}/pkgs/top-level/default.nix" (
          builtins.removeAttrs args [ "lib" ]
          // {
            config = settledConfig;
            stdenvStages =
              upstreamArgs:
              builtins.map onLib (
                stdenvStages (
                  upstreamArgs
                  // {
                    inherit lib config;
                  }
                )
              );
          }
        );

      # A nixpkgs config evaluated over `config.nix` of the source tree at
      # `src`, with its assertions and warnings applied, the way
      # upstream evaluates the `config` argument.
      checkedConfig =
        lib: configEval: value:
        let
          failed = lib.filter (x: !x.assertion) configEval.config.assertions;
        in
        if failed != [ ] then
          throw "Failed assertions in the nixpkgs package config:\n${
            lib.concatMapStringsSep "\n" (x: "- ${x.message}") failed
          }"
        else
          lib.showWarnings configEval.config.warnings value;

      evaluateConfig =
        src: lib: config:
        let
          configEval = lib.evalModules {
            class = "nixpkgsConfig";
            # The composed lib, as every caisson evaluation hands it to
            # its modules; without it the module system passes the lib
            # upstream built `lib/modules.nix` with.
            specialArgs.lib = lib;
            modules = [
              "${src}/pkgs/top-level/config.nix"
              {
                _file = "nixpkgs.config";
                inherit config;
              }
            ];
          };
        in
        checkedConfig lib configEval configEval.config;

      # Caisson's options in the nixpkgs config class, under `caisson`
      # so that none shadows an upstream option, present or future.
      # `config.nix` of nixpkgs takes a definition of an option nothing
      # declares as a free-form config value, and so would take a
      # misspelled option under `caisson`. `caisson` is an option of a
      # submodule type, so the module system refuses a definition under
      # it that no option declares. The error names the undeclared
      # option, and it suggests a declared option when one has a close
      # name.
      caissonConfigModule =
        { parent }:
        { lib, ... }:
        {
          _file = "lib.caisson.nixpkgs.mkConfiguration";
          options.caisson = lib.mkOption {
            description = "The options of caisson in a nixpkgs package config.";
            default = { };
            type = lib.types.submodule {
              options.nixpkgs = caissonNixpkgsOptions { inherit lib parent; };
            };
          };
        };

      # The options under `caisson.nixpkgs` of a package config.
      caissonNixpkgsOptions =
        {
          lib,
          parent,
        }:
        {
          systems = lib.mkOption {
            description = ''
              This option lists the systems that a package config builds
              a package set for. The package config has a child for each
              system. See [Package configs](../guides/package-configs.md).

              The option exists in a package config, a configuration of
              the `nixpkgsConfig` class. A package config with no
              systems is refused.
            '';
            example = [ "aarch64-linux" ];
            type = lib.types.listOf lib.types.str;
            default =
              if (parent.systems or null) == null then
                throw ''
                  caisson.nixpkgs: the nixpkgs package config builds a set for each system of
                  the level it is declared at, but that level declares none. Declare `systems`
                  in the mkLib call (e.g. `systems = [ "x86_64-linux" ];`), or set
                  `caisson.nixpkgs.systems` in the config's module.
                ''
              else
                parent.systems;
            defaultText = lib.literalMD "the `systems` given to `mkLib`, or the systems in force where the package config is declared";
          };
          overlays = lib.mkOption {
            description = ''
              This option selects the package overlays that the package
              sets of a package config apply. See
              [Package configs](../guides/package-configs.md).

              Each entry is a package overlay registry entry. The sets
              apply each entry after the entries it imports, and each
              key once. The entries named `core` or `<project>/core`
              apply before them whatever this option selects. A
              definition replaces the default.
            '';
            type = lib.types.listOf lib.types.raw;
            default = defaultPkgOverlays parent;
            defaultText = lib.literalMD "every registry entry named `default` or `<project>/default`";
            example = lib.literalExpression "[ lib.caisson.pkgOverlays.default ]";
          };
          extraOverlays = lib.mkOption {
            description = ''
              This option adds package overlays to the selection that
              `caisson.nixpkgs.overlays` holds, its default or its
              definition. See
              [Package configs](../guides/package-configs.md).
            '';
            type = lib.types.listOf lib.types.raw;
            default = [ ];
            example = lib.literalExpression "[ lib.caisson.pkgOverlays.tools ]";
          };
        };

      # A package config, as `mkConfiguration` returns it: it holds its
      # integration as `type`, as `caisson-core.mkConfiguration` makes
      # a configuration, and it is called through `__functor`
      # (`packageConfigOf`).
      finalizeConfiguration = args: {
        type = "nixpkgs";
        __functor = _self: packageConfigOf args;
      };

      # Finalize a package config: evaluate it and build its sets. `lib`
      # is the lib the constructor was called through, the lib the
      # config is declared under.
      packageConfigOf =
        args:
        { name, parent }:
        let
          lib = final;
          # The manifest of the lib, which the package config is
          # declared on, naming the package config for the messages.
          libManifest = (final.caisson-core.libManifest or { }) // {
            type = "nixpkgs";
            inherit name;
          };
          src = toString (resolveEcosystemSrc {
            explicit = args.ecosystemSrc or null;
            manifest = libManifest;
          });
          registry = lib.caisson.modules.nixpkgsConfig or { };
          # The selection over the registry, as every integration makes
          # it (`moduleImportsOf`): `moduleImports`, `extraModuleImports`,
          # and `excludedDefaultModuleImports`, with their class, shape,
          # and inline-exclusion refusals.
          moduleImports = selection.moduleImportsOf "nixpkgsConfig" {
            inherit lib;
            manifest = libManifest;
          } args registry;
          # The config's module: the module passed, else the configuration
          # registered under the config's name
          # (`configs/nixpkgs/<name>`). The config `default` has no
          # module where nothing is registered under its name, so the
          # config `default` that mkLib implies needs no registration.
          configModule = selection.configModuleOf {
            inherit lib name;
            integration = "nixpkgs";
            configModule = args.configModule or null;
            optional = name == "default";
          };
          configEval = lib.evalModules {
            class = "nixpkgsConfig";
            # The composed lib, so a config module uses
            # `lib.caisson.pkgOverlays` and the rest of the lib the
            # config is declared under.
            specialArgs.lib = lib;
            modules = [
              "${src}/pkgs/top-level/config.nix"
              (caissonConfigModule { inherit parent; })
            ]
            ++ selection.coreModules registry
            ++ moduleImports
            ++ (if configModule == null then [ ] else [ configModule ]);
          };
          caissonConfig = configEval.config.caisson.nixpkgs;
          # The systems of the package config. A package config with no
          # systems builds no package set, which is a mistake: the
          # level it is declared at lists no systems, or its module
          # sets an empty list.
          systems =
            if caissonConfig.systems == [ ] then
              throw ''
                caisson.nixpkgs: the nixpkgs package config `${name}` builds a set for each of
                its systems, but it has none. Declare `systems` in the mkLib call
                (e.g. `systems = [ "x86_64-linux" ];`), or set `caisson.nixpkgs.systems` in
                the config's module.
              ''
            else
              caissonConfig.systems;
          # The config handed to nixpkgs: the config that
          # `ecosystemArgs.config` gives, evaluated as nixpkgs evaluates
          # its `config` argument, or else the evaluated config without
          # caisson's options.
          config =
            if ecosystemArgs ? config then
              evaluateConfig src lib ecosystemArgs.config
            else
              checkedConfig lib configEval (builtins.removeAttrs configEval.config [ "caisson" ]);
          # The project's scope, `pkgs.<project>`, present in every
          # set even when nothing contributes to it.
          projectName = parent.name or null;
          scopeOverlay = final': prev': { ${projectName} = prev'.${projectName} or { }; };
          overlays =
            (if projectName == null then [ ] else [ scopeOverlay ])
            ++ lib.caisson-core.pkgOverlaysFor appliedPkgOverlays;
          appliedPkgOverlays =
            corePkgOverlays parent ++ caissonConfig.overlays ++ caissonConfig.extraOverlays;
          ecosystemArgs = if (args.ecosystemArgs or null) == null then { } else args.ecosystemArgs;
          # The package overlays the sets apply: those the config
          # selects, or none when `ecosystemArgs.overlays` replaces them.
          recordedPkgOverlays =
            if ecosystemArgs ? overlays then [ ] else builtins.map (entry: entry.key) appliedPkgOverlays;

          # The set of this package config for `system`, as a manifest.
          # With `trace`, the set is built on its lib with
          # `callPackageWith` replaced by the tracing version of
          # trace.nix.
          setFor =
            { trace }:
            system:
            let
              traceOf =
                if trace then
                  import ./trace.nix {
                    set = {
                      config = name;
                      inherit system;
                    };
                  }
                else
                  setLib: setLib;
              setManifest = {
                _type = "caisson-manifest";
                type = "nixpkgs";
                name = system;
                parent = manifest;
                ancestors = manifest.ancestors ++ [ manifest ];
                nearest = manifest.nearest // {
                  nixpkgs = manifest;
                };
                inputs = [ ];
                childless = false;
                children = { };
                inherit system;
                entries = recordedPkgOverlays;
                # The composed arguments that `ecosystemArgs` replaces.
                replacedArgs = builtins.attrNames (
                  builtins.intersectAttrs ecosystemArgs {
                    lib = null;
                    localSystem = null;
                    system = null;
                    config = null;
                    overlays = null;
                  }
                );
                # The names of the namespaces of the lib the config is
                # declared under (`namespacesOf`).
                namespaces = final.caisson.integrations.namespacesOf final;
                value = pkgs;
                # The set built with `newArgs` merged over the arguments
                # of this set, as the `nixpkgsFun` that
                # `pkgs/top-level/stage.nix` receives builds `pkgsCross`
                # and the other variants of the set. `mkTopPkgSet` builds
                # the set of a `localSystem` and a `crossSystem` with it.
                nixpkgsFun = newArgs: instantiate src (setArgs // newArgs);
              };
              setArgs = {
                lib = traceOf (packageSetLib src (lib.caisson-core.withManifests { pkgsManifest = setManifest; }));
                localSystem = { inherit system; };
                inherit config overlays;
              }
              // ecosystemArgs
              // (
                if ecosystemArgs ? config then
                  { config = evaluateConfig src setArgs.lib ecosystemArgs.config; }
                else
                  { }
              );
              pkgs = instantiate src setArgs;
            in
            setManifest;

          manifest = {
            _type = "caisson-manifest";
            type = "nixpkgs";
            inherit name parent;
            ancestors = (parent.ancestors or [ ]) ++ [ parent ];
            nearest = parent.nearest or { };
            # The history of the library the config is declared under,
            # as every manifest holds the history of its parent.
            history = parent.history or [ ];
            inputs = [ ];
            # A package config has no child configurations:
            # its sets are built from the config. So its childless and
            # full manifests coincide.
            childless = false;
            inherit systems;
            ecosystemSrc = src;
            # The names of the namespaces of the lib the config is
            # declared under (`namespacesOf`).
            namespaces = final.caisson.integrations.namespacesOf final;
            # Where each part of the stack the sets use came from. The
            # general utilities and the module system come from the
            # library of the composition. The package set comes from
            # `nixpkgs`, and so do the package-set libraries of its lib,
            # which `libraries` lists by their top-level names.
            ecosystems = {
              nixpkgs-lib = selection.ecosystemAccountOf {
                name = "nixpkgs-lib";
                context = "the nixpkgs-lib entry";
              } { };
              # A refused source fails the sets built from it, where
              # they are forced, so the account carries no refusal.
              nixpkgs =
                builtins.removeAttrs (ecosystemAccountOf { explicit = args.ecosystemSrc or null; }) [ "refusal" ]
                // {
                  libraries = packageSetNames src;
                };
            };
            pkgOverlays = recordedPkgOverlays;
            value = configEval;
            inherit config;
            children.nixpkgs = final.genAttrs systems (setFor {
              trace = false;
            });
            # The same sets, traced: each package carries how it was
            # made (trace.nix). Only an inspection forces it, so an
            # ordinary evaluation builds no traced set.
            traced.children.nixpkgs = final.genAttrs systems (setFor {
              trace = true;
            });
          };
        in
        manifest;

      integration = selection.mkIntegration {
        name = "nixpkgs";
        class = "nixpkgsConfig";
        /**
          Declares one package config, in the `pkgSets` passed to
          `mkLib`. A package config sets nixpkgs options, such as
          `allowUnfree`, and the integration builds a package set for
          each of its systems from it.

          It returns a configuration that `mkLib` calls as a function
          `{ name, parent }: manifest`. The manifest has these
          attributes:

          - `type = "nixpkgs"`;
          - `name`, the package config name;
          - `systems`;
          - `value`, the evaluation result;
          - `config`, the config passed to nixpkgs, which is the config
            that `ecosystemArgs.config` gives where it is given;
          - `namespaces`, the names in `lib.caisson` and
            `lib.caisson-core` of the lib the config is declared under,
            as [`namespacesOf`](lib-caisson-integrations.md#lib.caisson.integrations.namespacesOf)
            gives them;
          - a package set for each system under
            `children.nixpkgs.<system>`, whose `value` is the package
            set and which records the same `namespaces`.

          A package config takes the names that the nixpkgs `config`
          takes. The nixpkgs `config.nix` declares options such as
          `allowUnfree`, and it keeps any other name as a free-form
          value. The options under `caisson` are not free-form. A
          definition under `caisson` that no option declares is refused.
          The module system reports it with its error for an option that
          does not exist. The error names the undeclared option. It
          suggests a declared option when one has a close name. These
          options under `caisson.nixpkgs` declare the package sets:

          - `caisson.nixpkgs.systems` is the systems to build a package
            set for. It defaults to the `systems` given to `mkLib`. A
            package config that ends up with no systems is an error,
            which says to declare them.
          - `caisson.nixpkgs.overlays` is the entries of the package
            overlay registry that the package sets apply. Each entry
            comes after the entries it imports, and each key appears
            once. It defaults to each entry named `default` or
            `<project>/default`, and a definition replaces that default.
          - `caisson.nixpkgs.extraOverlays` is entries applied in
            addition to `overlays`, whichever selection that is. A
            package config that adds an entry with it keeps the default:
            `caisson.nixpkgs.extraOverlays = [ lib.caisson.pkgOverlays.<name> ];`.

          `pkgs/top-level/default.nix` in the nixpkgs source builds each
          package set. A package set is checked, refused, or warned about
          as `import nixpkgs` from the same revision checks, refuses, or
          warns about it. caisson passes `pkgs/top-level/default.nix` the
          stdenv stages, and each stage builds `stage.nix` with the
          package set's library. That library is the composed library
          with `pkgsManifest` filled in and with the source's package-set
          libraries merged over it.
          [Ecosystem sources](../concepts/ecosystem-sources.md#the-nixpkgs-keys)
          describes that merge. `pkgs.lib` is that library, and
          `pkgs.lib.caisson.pkgsManifest` is the manifest for the package
          set. The derivations are those that
          `import nixpkgs { system; config; overlays; }` produces.

          # Inputs

          Takes an attribute set with these attributes:

          `configModule` (Null | Module; default `null`)

          : The module of the package config, of class `nixpkgsConfig`:
            the nixpkgs options at the configuration root, and the
            caisson options under `caisson.nixpkgs`. When it is null, the
            configuration registered under the same attribute name as the
            package config, such as `lib.caisson.configs.nixpkgs.stable`
            for `pkgSets.stable`. The package config `default` with
            neither evaluates with no module from the flake. Another
            package config with neither is refused, and passes
            `configModule = { }` to evaluate with no module from the
            flake.

          `moduleImports` (Null | (Lib -> [Module]); default `null`)

          : The selection over `lib.caisson.modules.nixpkgsConfig`. When
            it is null, every entry named `default`.

          `extraModuleImports` (Null | (Lib -> [Module]); default `null`)

          : A selection added to that selection, whichever it is.

          `excludedDefaultModuleImports` (Null | (Lib -> [Module]); default `null`)

          : Registered modules removed from the default selection,
            matched by registry key. A module with no registry key is
            refused.

          `ecosystemSrc` (Null | (AttrSet -> Source); default `null`)

          : A function that takes `dependencies` and returns the nixpkgs
            source tree for this package config. It replaces the
            `nixpkgs` key for this evaluation and nothing else. A value
            given in place of the function is refused. When it is null,
            the source tree resolves from what the composition declares
            (see [Ecosystem sources](../concepts/ecosystem-sources.md)).

          # Type

          ```
          mkConfiguration ::
            {
              configModule? :: Null | Module;
              moduleImports? :: Null | (Lib -> [Module]);
              extraModuleImports? :: Null | (Lib -> [Module]);
              excludedDefaultModuleImports? :: Null | (Lib -> [Module]);
              ecosystemSrc? :: Null | (AttrSet -> Source);
            }
            -> Configuration
          ```

          # Examples

          A package config on another nixpkgs revision:

          ```nix
          pkgSets = lib: {
            stable = lib.caisson.nixpkgs.mkConfiguration {
              ecosystemSrc = dependencies: dependencies.nixpkgs-stable;
            };
          };
          ```
        */
        mkConfiguration =
          {
            configModule ? null,
            moduleImports ? null,
            extraModuleImports ? null,
            excludedDefaultModuleImports ? null,
            ecosystemSrc ? null,
          }@args:
          finalizeConfiguration args;
        /**
          The variant of
          [`mkConfiguration`](lib.md#lib.caisson.nixpkgs.mkConfiguration)
          that also takes `ecosystemArgs`, merged into each instantiation
          of a package set over the composed arguments, last, such as
          `crossSystem`, `crossOverlays`, and `stdenvStages`. A key given
          there replaces the composed one. `overlays` replaces the package
          overlays the config selects and the project's scope
          `pkgs.<project>`. `config` replaces the config that the config
          module evaluates, and is evaluated as nixpkgs evaluates its
          `config` argument. `localSystem` or `system` builds another
          platform under the key of each system. `lib` replaces the lib
          that caisson builds the set on.

          # Inputs

          Takes an attribute set with these attributes:

          `configModule` (Null | Module; default `null`)

          : As for `mkConfiguration`.

          `moduleImports` (Null | (Lib -> [Module]); default `null`)

          : As for `mkConfiguration`.

          `extraModuleImports` (Null | (Lib -> [Module]); default `null`)

          : As for `mkConfiguration`.

          `excludedDefaultModuleImports` (Null | (Lib -> [Module]); default `null`)

          : As for `mkConfiguration`.

          `ecosystemSrc` (Null | (AttrSet -> Source); default `null`)

          : As for `mkConfiguration`.

          `ecosystemArgs` (Null | AttrSet; default `null`)

          : Merged into each instantiation, last, replacing the composed
            key of the same name.

          # Type

          ```
          mkConfigurationWithEcosystemArgs ::
            {
              configModule? :: Null | Module;
              moduleImports? :: Null | (Lib -> [Module]);
              extraModuleImports? :: Null | (Lib -> [Module]);
              excludedDefaultModuleImports? :: Null | (Lib -> [Module]);
              ecosystemSrc? :: Null | (AttrSet -> Source);
              ecosystemArgs? :: Null | AttrSet;
            }
            -> Configuration
          ```
        */
        mkConfigurationWithEcosystemArgs =
          {
            configModule ? null,
            moduleImports ? null,
            extraModuleImports ? null,
            excludedDefaultModuleImports ? null,
            ecosystemSrc ? null,
            ecosystemArgs ? null,
          }@args:
          finalizeConfiguration args;
        extra = {

          # The package configs declared at this lib, by config name:
          # each config's manifest, with a set per system under
          # `children.nixpkgs.<system>`. Empty until the full lib, where
          # mkLib has recorded them.
          pkgSets = final.caisson-core.libManifest.pkgSets or { };

          /**
            Makes a repository that is a package set usable the way a
            nixpkgs checkout is, such as with `nix-build -A`. It turns a
            package config into what the tools that evaluate a nixpkgs
            checkout take. The repository's `default.nix` ends with
            `lib.caisson.nixpkgs.mkTopPkgSet lib.caisson.nixpkgs.pkgSets.default`.

            The result is the package set for the current system, with a
            `__functor`. The functor takes `system`, `localSystem`,
            `crossSystem`, `config`, and `overlays`, the `import nixpkgs`
            arguments that a package set is built from. It returns the
            package set for the platforms those arguments name.

            The commands that evaluate a file, such as `nix-build`,
            `nix-instantiate`, `nix repl -f`, and `nix eval -f`, call a
            functor the way they call a lambda. They pass it the arguments
            given with `--arg` and `--argstr`. Nix has done this since
            1.11, and Lix does the same. So `nix-build -A hello` builds
            `hello` from the package set that the functor returns for the
            current system. `nix-build -A hello --argstr system aarch64-linux`
            builds it from the package set for `aarch64-linux`. An
            expression that imports the file and does not call it, such as
            `(import ./.).hello`, gets the package set for the current
            system. `import ./. { system = "aarch64-linux"; }` calls the
            functor.

            The package set's manifest is
            `pkgs.lib.caisson.pkgsManifest`, whose parent is the package
            config, so nothing else is added to it.

            # Inputs

            `packageConfig`

            : The manifest of a package config, such as
              `lib.caisson.nixpkgs.pkgSets.default`.

            The functor takes an attribute set with these attributes:

            `system` (Null | String; default `null`)

            : The system. Null means `builtins.currentSystem`. Pure
              evaluation has no current system. The result is then the
              functor alone, and a call without `system` is refused. A
              command passes `--argstr system`, and an expression passes
              `system`. A system that the package config builds no package
              set for is refused, with the systems it does build. The
              result is the functor alone as well when the package config
              builds no package set for the current system. A call for a
              system that it does build gives that package set. The
              refusals open with `caisson.nixpkgs`.

            `localSystem` (Null | String | AttrSet; default `null`)

            : Takes the place of `system`, as a system string or an
              attribute set that `lib.systems.elaborate` takes. A call
              that passes both is refused, as `import nixpkgs` refuses it.
              Its `system` picks the package set. A `localSystem` that
              elaborates to another platform than that `system`, such as
              one that sets `gcc.arch`, gives the package set built from
              it with the arguments from the package config.

            `crossSystem` (Null | String | AttrSet; default `null`)

            : Gives the package set that cross-compiles for it. That
              package set is built with the arguments from the package
              config, as the package sets in `pkgsCross` are built. A
              `crossSystem` that elaborates to the local platform gives
              the package set for the local platform. The derivations are
              those that `import nixpkgs { system; crossSystem; config; overlays; }`
              produces.

            `config` (AttrSet; default `{ }`)

            : Must be empty. The nixpkgs config is the package config,
              declared in `configs/nixpkgs/<name>`.

            `overlays` ([Overlay]; default `[ ]`)

            : Applied over what the package config selects, through
              `appendOverlays` in the package set.

            # Type

            ```
            mkTopPkgSet :: AttrSet -> Pkgs
            ```
          */
          mkTopPkgSet =
            packageConfig:
            let
              context = "caisson.nixpkgs";
              sets = packageConfig.children.nixpkgs;
              setAt =
                system:
                if sets ? ${system} then
                  sets.${system}
                else
                  throw ''
                    ${context}: the package config `${packageConfig.name}` has no set for
                    `${system}`; it builds ${
                      if sets == { } then
                        "no sets"
                      else
                        "sets for " + builtins.concatStringsSep ", " (builtins.attrNames sets)
                    }. Add the system to `systems` in the mkLib call, or to
                    `caisson.nixpkgs.systems` in the config's module.
                  '';
              call =
                {
                  system ? null,
                  localSystem ? null,
                  crossSystem ? null,
                  config ? { },
                  overlays ? [ ],
                }:
                let
                  local =
                    if localSystem != null then
                      localSystem
                    else if system != null then
                      { inherit system; }
                    else
                      {
                        system =
                          builtins.currentSystem or (throw ''
                            ${context}: pure evaluation has no current
                            system; pass `system` or `localSystem` to the set
                            that `mkTopPkgSet` returns.
                          '');
                      };
                  localPlatform = final.systems.elaborate local;
                  set = setAt localPlatform.system;
                  native =
                    if
                      final.systems.equals localPlatform (final.systems.elaborate { inherit (localPlatform) system; })
                    then
                      set.value
                    else
                      set.nixpkgsFun { localSystem = local; };
                  crossed =
                    if
                      crossSystem == null || final.systems.equals (final.systems.elaborate crossSystem) localPlatform
                    then
                      native
                    else
                      set.nixpkgsFun {
                        localSystem = local;
                        inherit crossSystem;
                      };
                in
                if system != null && localSystem != null then
                  throw ''
                    ${context}: `system` and `localSystem` name the same platform, and the
                    call of the set that `mkTopPkgSet` returns passes both. Pass one of them.
                  ''
                else if config != { } then
                  throw ''
                    ${context}: the set's nixpkgs config is the
                    package config `${packageConfig.name}`, declared in its module
                    (configs/nixpkgs/${packageConfig.name}); a `config` argument
                    cannot replace it.
                  ''
                else if overlays == [ ] then
                  crossed
                else
                  crossed.appendOverlays overlays;
              current =
                if builtins ? currentSystem && sets ? ${builtins.currentSystem} then
                  sets.${builtins.currentSystem}.value
                else
                  { };
            in
            current // { __functor = _self: call; };

          /**
            Reads the trace attached to a package in a traced package
            set, as plain data. A package config records `traced` in
            its manifest, as [`traced`](lib.md#traced) describes.

            The steps run from the last step back to the `callPackage`,
            and each gives the derivation it made by its `drvPath`. `from`
            is the `drvPath` of the derivation the step was applied to.
            It returns null for a value that has no trace.

            Take a `hello` made by
            `(hello.override { }).overrideAttrs (_: { pname = "hello-traced"; })`
            in the traced package set for the `default` package config.
            Its steps are `overrideAttrs`, `override`, and `callPackage`.
            The `callPackage` step's `file` is
            `pkgs/by-name/he/hello/package.nix`, and its `set` is
            `{ config = "default"; system = "x86_64-linux"; }`.

            # Inputs

            `value`

            : A package from a traced package set, or any other value.

            # Type

            ```
            traceChainOf :: a -> Null | [Step]

            Step :: {
              step ::
                "callPackage"
                | "override"
                | "overrideAttrs"
                | "overrideDerivation";
              drvPath :: String;
              from :: Null | String;
              touched :: Null | [String];
              position :: Null | { file :: String; line :: Int; ... };
              # on the callPackage step:
              file :: Null | String;
              resolved :: [String];
              set :: { config :: String; system :: String; };
            }
            ```
          */
          traceChainOf =
            value:
            let
              chain =
                current:
                let
                  record = current.caissonTrace;
                in
                [
                  (
                    record
                    // {
                      inherit (current) drvPath;
                      from = if record.from == null then null else record.from.drvPath;
                    }
                  )
                ]
                ++ (if record.from == null then [ ] else chain record.from);
            in
            if builtins.isAttrs value && value ? caissonTrace then chain value else null;

          /**
            Calls `makeScope` over a package set, and passes the scope
            function the scope's `callPackage`.

            # Inputs

            `pkgs`

            : The package set whose `newScope` the scope is made with.

            `scopeFunction`

            : A function that takes `callPackage` and returns the
              packages of the scope.

            # Type

            ```
            mkScope ::
              Pkgs -> (((Path | Function) -> AttrSet -> a) -> AttrSet) -> Scope
            ```
          */
          mkScope = (
            pkgs: scopeFunction: final.makeScope pkgs.newScope (scope: scopeFunction scope.callPackage)
          );

          /**
            Turns a scope function, or the path of a file that contains
            one, into a nixpkgs overlay that a project registers as a
            package overlay. The overlay merges the scope under the attribute
            `name`, over what an earlier overlay put there.

            The function takes `callPackage`, or an attribute set pattern
            that names `callPackage`, `lib`, or both, and gets the ones it
            names. A pattern that names neither, such as `{ ... }:`, is
            called with `callPackage` and fails, since Nix cannot tell it
            from a function of one argument. `lib` is the composed
            library, so the function gets the sources that the
            composition pins as `lib.caisson.dependencies.<name>`.

            # Inputs

            `pkgs`

            : The scope function, or a path to import it from.

            `name`

            : The package set attribute that the scope is merged under.

            # Type

            ```
            mkPackagesOverlay :: (Path | Function) -> String -> Overlay
            ```

            # Examples

            ```nix
            {
              overlay = closure-lib.caisson.nixpkgs.mkPackagesOverlay (
                { callPackage, ... }:
                {
                  hello-site = callPackage ./hello-site.nix { };
                }
              ) "my-project";
            }
            ```
          */
          mkPackagesOverlay = (
            pkgs:
            let
              finalLib = final;
              reifiedPkgs = if builtins.isFunction pkgs then pkgs else import pkgs;
              reifiedPkgsArgs =
                if builtins.isFunction reifiedPkgs then builtins.functionArgs reifiedPkgs else { };
              pkgsExpectsContext = reifiedPkgsArgs != { };
            in
            (name: pkgsFinal: pkgsPrev: {
              "${name}" =
                (pkgsPrev."${name}" or { })
                // (finalLib.caisson.nixpkgs.mkScope pkgsFinal (
                  callPackage:
                  # A function with named arguments gets those of
                  # `callPackage` and `lib` it names.
                  if pkgsExpectsContext then
                    reifiedPkgs (
                      builtins.intersectAttrs reifiedPkgsArgs {
                        inherit callPackage;
                        lib = finalLib;
                      }
                    )
                  else
                    reifiedPkgs callPackage
                ));
            })
          );

          /**
            Wraps a nixpkgs overlay, or the path of a file that contains
            one, for registration beside package overlays. The overlay
            can take the named argument `{ lib }`, the composed library,
            and gets the pinned sources as
            `lib.caisson.dependencies.<name>`. The name is ignored.

            # Inputs

            `overlayFn`

            : The overlay, a function that takes `{ lib }` and returns
              an overlay, or a path to import either from.

            `name`

            : Ignored. It gives the result the shape that
              `mkPackagesOverlay` returns.

            # Type

            ```
            mkPolyfillOverlay :: (Path | Function) -> String -> Overlay
            ```
          */
          mkPolyfillOverlay = (
            overlayFn:
            let
              finalLib = final;
              reifiedOverlayFn = if builtins.isFunction overlayFn then overlayFn else import overlayFn;
              reifiedOverlayFnArgs =
                if builtins.isFunction reifiedOverlayFn then builtins.functionArgs reifiedOverlayFn else { };
              overlayExpectsContext = reifiedOverlayFnArgs != { };
              resolvedOverlayFn =
                if overlayExpectsContext then reifiedOverlayFn { lib = finalLib; } else reifiedOverlayFn;
            in
            _name: pkgsFinal: pkgsPrev:
            resolvedOverlayFn pkgsFinal pkgsPrev
          );

          types = {

            nixpkgsOverlay = final.mkOptionType {
              name = "nixpkgs-overlay";
              description = "nixpkgs overlay";
              check = final.isFunction;
              merge = final.mergeOneOption;
            };

            nixpkgs = final.mkOptionType {
              name = "nixpkgs";
              description = "An evaluation of Nixpkgs; the top level attribute set of packages";
              check = builtins.isAttrs;
            };

          };

        };
      };
    in
    {
      caisson = (prev.caisson or { }) // {
        nixpkgs =
          prevNs
          // integration.namespace
          // {
            types = (prevNs.types or { }) // integration.namespace.types;
          };
      };
    }
  );

}
