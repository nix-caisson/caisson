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
        context = "lib.caisson.nixpkgs.mkConfiguration";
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
            description = "The systems this package config builds a package set for, one child per system.";
            type = lib.types.listOf lib.types.str;
            default =
              if (parent.systems or null) == null then
                throw ''
                  The nixpkgs package config builds a set for each system of the level it is
                  declared at, but that level declares none. Declare `systems` in the mkLib call
                  (e.g. `systems = [ "x86_64-linux" ];`), or set `caisson.nixpkgs.systems`
                  in the config's module.
                ''
              else
                parent.systems;
            defaultText = lib.literalMD "the systems of the level the config is declared at";
          };
          overlays = lib.mkOption {
            description = "The package overlay registry entries the sets of this package config apply, each after the entries it imports and each key once. The entries named `core` or `<project>/core` apply before them whatever this selects.";
            type = lib.types.listOf lib.types.raw;
            default = defaultPkgOverlays parent;
            defaultText = lib.literalMD "every registry entry named `default` or `<project>/default`";
          };
          extraOverlays = lib.mkOption {
            description = "Package overlay registry entries applied in addition to `overlays`. A definition of `overlays` replaces its default, and a definition here adds to the selection `overlays` holds, its default or its definition.";
            type = lib.types.listOf lib.types.raw;
            default = [ ];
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
          src = toString (resolveEcosystemSrc {
            explicit = args.ecosystemSrc or null;
            # The manifest of the lib, which the package config is
            # declared on, naming the package config for the messages.
            manifest = (final.caisson-core.libManifest or { }) // {
              type = "nixpkgs";
              inherit name;
            };
          });
          registry = lib.caisson.modules.nixpkgsConfig or { };
          # The selection over the registry: `moduleImports` and
          # `extraModuleImports` are functions of the lib the config is
          # declared under, and the default is every entry named
          # `default`, less the entries `excludedDefaultModuleImports`
          # selects, matched by the key of the registry entry.
          excluded =
            if (args.excludedDefaultModuleImports or null) == null then
              [ ]
            else
              args.excludedDefaultModuleImports lib;
          hasRegistryKey = module: builtins.isAttrs module && final.hasPrefix "modules." (module.key or "");
          excludedKeys = builtins.map (module: module.key) (builtins.filter hasRegistryKey excluded);
          # Guard: an exclusion is matched by registry key, so a module
          # with no registry key, an inline module, is refused, as the
          # other integrations refuse it. A `refusalModule` stands in
          # the evaluation of the config, so the sets built from it fail.
          refusedExclusions =
            if builtins.all hasRegistryKey excluded then
              [ ]
            else
              [
                (selection.refusalModule ''
                  The exclusions from the default selection of the nixpkgsConfig class hold a
                  module with no registry key, given in `excludedDefaultModuleImports` of the
                  package config `${name}`. An exclusion is matched by registry key, so it names
                  registry entries alone, as `lib.caisson.modules.nixpkgsConfig.<name>`.
                '')
              ];
          moduleImports =
            if (args.moduleImports or null) == null then
              builtins.filter (module: !(builtins.elem (module.key or null) excludedKeys)) (
                selection.defaultModuleImports registry
              )
              ++ refusedExclusions
            else
              args.moduleImports lib;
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
            # The composed lib, so a config module reads
            # `lib.caisson.pkgOverlays` and the rest of the lib the
            # config is declared under.
            specialArgs.lib = lib;
            modules = [
              "${src}/pkgs/top-level/config.nix"
              (caissonConfigModule { inherit parent; })
            ]
            ++ selection.coreModules registry
            ++ moduleImports
            ++ (if (args.extraModuleImports or null) == null then [ ] else args.extraModuleImports lib)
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
                The nixpkgs package config `${name}` builds a set for each of its systems, but it
                has none. Declare `systems` in the mkLib call (e.g. `systems = [ "x86_64-linux" ];`),
                or set `caisson.nixpkgs.systems` in the config's module.
              ''
            else
              caissonConfig.systems;
          # The config handed to nixpkgs: the evaluated config without
          # caisson's options.
          config = checkedConfig lib configEval (builtins.removeAttrs configEval.config [ "caisson" ]);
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
                entries = builtins.map (entry: entry.key) appliedPkgOverlays;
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
              // ecosystemArgs;
              pkgs = instantiate src setArgs;
            in
            setManifest;

          manifest = {
            _type = "caisson-manifest";
            type = "nixpkgs";
            inherit name parent;
            ancestors = (parent.ancestors or [ ]) ++ [ parent ];
            nearest = parent.nearest or { };
            inputs = [ ];
            # A package config has no child configurations:
            # its sets are built from the config. So its childless and
            # full manifests coincide.
            childless = false;
            inherit systems;
            ecosystemSrc = src;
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
              # they are read, so the account carries no refusal.
              nixpkgs =
                builtins.removeAttrs (ecosystemAccountOf { explicit = args.ecosystemSrc or null; }) [ "refusal" ]
                // {
                  libraries = packageSetNames src;
                };
            };
            pkgOverlays = builtins.map (entry: entry.key) appliedPkgOverlays;
            value = configEval;
            inherit config;
            children.nixpkgs = final.genAttrs systems (setFor {
              trace = false;
            });
            # The same sets, traced: each package carries how it was
            # made (trace.nix). Only an inspection reads it, so an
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
        mkConfiguration =
          {
            # The package config's module, of class nixpkgsConfig:
            # nixpkgs' options at the top level, caisson's under
            # `caisson.nixpkgs`. When absent, the configuration
            # registered under the config's name
            # (`lib.caisson.configs.nixpkgs.<name>`), if any.
            # Further modules of the class are selected with
            # `moduleImports`, from the registry.
            configModule ? null,
            # The selection over the nixpkgsConfig class of the
            # registry; every entry named `default` when absent.
            moduleImports ? null,
            extraModuleImports ? null,
            excludedDefaultModuleImports ? null,
            # The nixpkgs source tree: a function of the dependencies
            # passed to mkLib that returns it, `dependencies:
            # dependencies.nixpkgs`. When absent, resolved from the
            # composition's declarations.
            ecosystemSrc ? null,
          }@args:
          finalizeConfiguration args;
        # The same arguments and `ecosystemArgs`, the instantiation's
        # arguments (`crossSystem`, `crossOverlays`, `stdenvStages`)
        # merged over the composed arguments last, for every set.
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

          # A package config as what the legacy readers take (`import
          # ./. { }`, `nix-build -A`, `nix-shell -p`, `nix-env -f`,
          # `nix repl -f`): the set for the current system, with
          # `__functor` taking the legacy arguments and returning the
          # set for the system asked for. The commands that evaluate a
          # file (`nix-build`, `nix-instantiate`, `nix repl -f`, and
          # `nix eval -f`) call a functor the way they call a lambda,
          # with the arguments of `--arg` and `--argstr`, in every Nix
          # release since 1.11 and in Lix. So `nix-build -A hello`
          # builds from the set the functor returns for the current
          # system, and `nix-build -A hello --argstr system aarch64-linux`
          # from the set for that system. An expression that imports the
          # file and does not call it reads the set for the current
          # system, and `import ./. { system = "aarch64-linux"; }` calls
          # the functor. `builtins.currentSystem` is the legacy default
          # and absent in pure evaluation. There the result is the
          # functor alone, and a call without `system` is refused, so a
          # command passes `--argstr system` and an expression passes
          # `system`. The result is the functor alone as well where the
          # package config builds no set for the current system, so a
          # call for a system it builds a set for still gives that set.
          #
          # `localSystem` takes the place of `system`, as in
          # `import nixpkgs`, which refuses the two together. Its
          # `system` picks the set, and a `localSystem` that elaborates
          # to another platform, such as one with `gcc.arch`, builds a
          # set from it with the `nixpkgsFun` of the set, as `pkgsCross`
          # is built. `crossSystem` builds the set that cross-compiles
          # for it the same way, unless it elaborates to the local
          # platform. `overlays` are applied over the config's
          # selection with the set's `appendOverlays`; a `config` is
          # refused, since the config is the package config's module.
          # Nothing beyond `__functor` is added: the set carries its
          # manifest in `pkgs.lib`.
          mkTopPkgSet =
            packageConfig:
            let
              context = "lib.caisson.nixpkgs.mkTopPkgSet";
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
                            system; pass `system` or `localSystem`.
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
                    call passes both. Pass one of them.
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

          # The trace of a package of a traced set (`traced` on a
          # package config manifest) as plain data: the steps from the
          # last down to the `callPackage`, each with the `drvPath` it
          # made, and `from` as the `drvPath` of the derivation it was
          # applied to. Null for a value that carries no trace.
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

          mkScope = (
            pkgs: scopeFunction: final.makeScope pkgs.newScope (scope: scopeFunction scope.callPackage)
          );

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
