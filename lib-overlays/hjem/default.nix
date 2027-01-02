# SPDX-License-Identifier: MIT
#
# The hjem integration: it owns the `hjem` class, hjem's class for the
# files and packages of a user. A hjem configuration declares the home
# directory of a user, evaluated per system, once for each system its parent evaluates its children for.
#
# hjem itself evaluates a user only inside its NixOS and nix-darwin
# modules, as a submodule of `hjem.users`; its standalone CLI evaluates
# no modules and reads a manifest. caisson evaluates the user with its
# own `evalModules` over hjem's user module, `modules/common/user.nix`,
# with the arguments hjem's OS modules give it: hjem's library as
# `hjem-lib`, the user's name as `name`, the package set as `pkgs`, and
# the `config` of the NixOS, nix-darwin, or system-manager
# configuration above it, if any, as `osConfig`, with its `options` as
# `osOptions`. The user's name is the
# attribute name of the configuration (`alice` for
# `caisson.children.hjem.alice`), unless a module of the
# configuration sets `user`.
#
# The outputs are what hjem's tools use: `manifest`, the version 3
# manifest of the user's files as hjem's OS modules write it,
# `manifestFile`, that manifest as a JSON file checked against hjem's
# schema, and `packages`. The configuration is published as
# `hjemConfigurations.<name>` with `manifest` and `packages`, which
# `hjem standalone switch --flake` evaluates. A failed assertion of the
# user fails `manifest`, `manifestFile`, `packages`, and the
# activations built from them.
#
# `standaloneActivationPackage` activates the configuration on its own.
# Its `activate` checks for drift against the configurations above it
# (`lib.caisson.integrations.driftCheckOf`), then runs
# `hjem standalone switch` with the manifest and the packages. When a
# configuration above the hjem configuration has an activation, it then
# activates the profiles nested in the hjem configuration. Otherwise the
# units that the hjem module `profile-activation` adds activate them. It
# is published as `caisson.activationPackage` beside `manifest` and
# `packages`.
# `hjem standalone switch --flake` run directly checks for no drift:
# hjem's manifest is a list of files, and the CLI runs no step that the
# configuration could add.
#
# A NixOS configuration activates its child hjem configurations
# with caisson's `generic` module `hjem-activation`, and gives
# them the home directory of the user's account with the hjem module
# `nixos-parent`.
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
      context = "caisson.hjem";

      resolveEcosystemSrc = final.caisson.integrations.resolveEcosystemSrc ecosystem;
      ecosystemAccountOf = final.caisson.integrations.ecosystemAccountOf ecosystem;
      ecosystem = {
        name = "hjem";
        context = "caisson.hjem";
        # The hjem flake or source tree holds the user module, the
        # library of hjem, the systemd module of a NixOS user, the
        # schema of the manifest, and the package of the hjem command.
        holds = [
          "modules/common/user.nix"
          "lib.nix"
          "modules/nixos/systemd.nix"
          "manifest/v3.cue"
          "cli/package.nix"
        ];
      };

      /**
        An evaluated hjem user's manifest, as hjem's OS modules write
        it: version 3, with an entry for every enabled file in the
        user's file sets (`files` and the `xdg` cache, config, data, and
        state files).

        # Inputs

        `hjemLib`

        : The hjem library, which provides `fileToJson`.

        `config`

        : The user module's evaluated `config`.

        # Type

        ```
        manifestOf :: AttrSet -> AttrSet -> { version :: Int; files :: [AttrSet]; }
        ```
      */
      manifestOf =
        hjemLib: config:
        let
          fileSets = [
            config.files
            config.xdg.cache.files
            config.xdg.config.files
            config.xdg.data.files
            config.xdg.state.files
          ];
        in
        {
          version = 3;
          files = builtins.concatMap (
            files:
            builtins.map hjemLib.fileToJson (builtins.filter (file: file.enable) (builtins.attrValues files))
          ) fileSets;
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

          name = manifest.name or null;
          inherit (manifest) system;
          what =
            if name != null then
              "the hjem configuration `${name}` for ${system}"
            else
              "this hjem configuration for ${system}";

          pkgSets = selection.pkgSetsForSystem { inherit context what; } manifest system;
          pkgs = selection.pkgSetOf { inherit context what; } manifest pkgSets;

          hjemLib = import "${src}/lib.nix" { inherit lib pkgs; };

          registry = lib.caisson.modules.hjem or { };
          frameworkModules = selection.frameworkModules "hjem" registry;
          moduleImports = selection.moduleImportsOf "hjem" { inherit lib manifest; } args;

          # The configuration's module: the module passed, else the
          # configuration registered under the configuration's name
          # (`configs/hjem/<name>`).
          configModule = selection.configModuleOf {
            inherit lib name;
            integration = "hjem";
            configModule = args.configModule or null;
          };

          # The system configuration the hjem configuration is nested
          # in, when there is one: the result of the childless
          # evaluation of the nearest NixOS, nix-darwin, or
          # system-manager configuration above it, whose evaluated
          # options hjem's modules receive as `osConfig`. The evaluation
          # result of a system-manager configuration is its system, with
          # the evaluated options in its `passthru`.
          systemConfiguration = selection.nearestOf [
            "nixos"
            "nix-darwin"
            "system-manager"
          ] manifest;

          # A user hjem's NixOS module embeds also imports hjem's
          # `modules/nixos/systemd.nix`, which declares the user's
          # systemd units and links them into the user's files, with the
          # `utils` and the options of the NixOS configuration. A hjem
          # configuration nested in a NixOS or system-manager configuration
          # that has `utils` gets the same; the minimal NixOS evaluator
          # gives none.
          systemConfigurationArgs =
            if systemConfiguration == null then
              { }
            else
              (systemConfiguration.value._module or { }).args
                or (((systemConfiguration.value.options or { })._module or { }).args.value or { });
          nixosUser =
            systemConfiguration != null
            && builtins.elem systemConfiguration.type [
              "nixos"
              "system-manager"
            ]
            && systemConfigurationArgs ? utils;

          # The user of a hjem configuration is the name it is declared
          # under, unless a module of the hjem configuration sets
          # another. A top configuration is declared under no name: the
          # name it holds is the name of the composition.
          declaredUnderAName = name != null && (manifest.parent.parent.type or "lib") != "lib";

          # What hjem's OS modules set on a user that caisson sets too:
          # the user's name from the name the configuration is declared
          # under, and hjem's default of not clobbering existing files.
          userModule = selection.caissonModule {
            key = "caisson.hjem.user";
            file = "caisson-hjem:user";
            module =
              { lib, ... }:
              {
                _file = "caisson-hjem:user";
                user = lib.mkIf declaredUnderAName (lib.mkDefault name);
                clobberFiles = lib.mkDefault false;
              };
          };

          # The module list, after hjem's user module, which imports a
          # module from the path of `pkgs`.
          moduleListAfterUser = [
            userModule
          ]
          ++ lib.optional nixosUser "${src}/modules/nixos/systemd.nix"
          ++ frameworkModules
          ++ moduleImports registry
          ++ (if configModule == null then [ ] else [ configModule ]);
          moduleList = [ "${src}/modules/common/user.nix" ] ++ moduleListAfterUser;

          deferred = final.caisson.integrations.deferOptionCheckBeside manifest unchecked evaluation;
          inherit (deferred) value;
          # The special arguments, and the module that refuses the
          # configuration where they name one caisson supplies.
          special =
            selection.ecosystemSpecialArgsOf
              {
                context = "caisson.hjem";
              }
              (
                {
                  inherit
                    lib
                    pkgs
                    ;
                  hjem-lib = hjemLib;
                }
                # The name of the user, which hjem's OS modules hand a user
                # as the name of its entry in `hjem.users`. A configuration
                # declared under no name gets the default of hjem's user
                # module, `_module.args.name`.
                // lib.optionalAttrs declaredUnderAName { inherit name; }
                # hjem's OS modules hand a user the evaluated options of the
                # system configuration as `osConfig` and their declarations
                # as `osOptions`, and the NixOS module also hands it `utils`.
                # hjem evaluates a user nowhere else, so a hjem configuration
                # with no system configuration above it gets neither.
                // lib.optionalAttrs (systemConfiguration != null) {
                  osConfig = systemConfiguration.value.config;
                  osOptions = systemConfiguration.value.options;
                }
                // lib.optionalAttrs nixosUser {
                  inherit (systemConfigurationArgs) utils;
                }
              )
              args;
          evaluationOf =
            modules:
            lib.evalModules (
              {
                class = "hjem";
                specialArgs = special.value;
                modules = modules ++ special.modules;
              }
              // selection.ecosystemArgsBeside { } args
            );
          evaluation = evaluationOf moduleList;
          # The evaluation caisson takes the nested configurations, the
          # exports and the checks from, whose module list needs no
          # package set (`deferOptionCheckBeside`).
          unchecked = evaluationOf (
            [ (selection.moduleOverPkgSetPlaceholder "${src}/modules/common/user.nix") ]
            ++ moduleListAfterUser
            ++ [ selection.uncheckedModule ]
          );
          inherit (value) config;

          # `manifest` and `packages`, and every output built from them,
          # fail with the messages of the user's failed assertions, and
          # carry its warnings.
          failed = builtins.map (assertion: assertion.message) (
            builtins.filter (assertion: !assertion.assertion) config.assertions
          );
          checked =
            output:
            if failed != [ ] then
              throw ''
                ${what}:
                ${lib.concatMapStringsSep "\n" (message: "- ${message}") failed}
              ''
            else
              lib.foldr (warning: lib.warn "${what}: ${warning}") output config.warnings;

          manifestValue = checked (manifestOf hjemLib config);

          manifestFile = pkgs.writeTextFile {
            name = "manifest-${config.user}.json";
            text = builtins.toJSON manifestValue;
            checkPhase = ''
              set -e
              export CUE_CACHE_DIR=$(pwd)/.cache
              export CUE_CONFIG_DIR=$(pwd)/.config
              ${lib.getExe pkgs.cue} vet -c ${src + "/manifest/v3.cue"} $target
            '';
          };
          packages = checked config.packages;
          cli = pkgs.callPackage "${src}/cli/package.nix" { };

          # The input of `hjem standalone switch --config`: the manifest,
          # read from the manifest file, and the store paths of the
          # packages, the value `hjemConfigurations.<name>` gives
          # `hjem standalone switch --flake`. The text that
          # `builtins.readFile` returns carries the references of the
          # manifest file as string context, which `builtins.fromJSON`
          # refuses, so the file drops that context. The store paths the manifest and the packages
          # name are in the closure of this file, and with it of the
          # standalone activation.
          standaloneConfig = pkgs.writeText "hjem-${config.user}-standalone.nix" ''
            {
              manifest = builtins.fromJSON (builtins.unsafeDiscardStringContext (builtins.readFile ${manifestFile}));
              packages = [
            ${lib.concatMapStrings (package: "    \"${package}\"\n") packages}  ];
            }
          '';

          # The activation of the hjem configuration runs
          # `hjem standalone switch`, then, for a hjem configuration
          # nested in a configuration with an activation, the activation
          # of each profile nested in the hjem configuration, which the
          # configuration above activates after the hjem configuration
          # when it is activated itself. A hjem configuration with no
          # such configuration above it activates its profiles with the
          # units in its files (the hjem module `profile-activation`).
          #
          # The configuration above does not run this activation: it
          # activates the hjem configuration with the units of its
          # module `hjem-activation`, which run `hjem internal
          # activate`. The standalone activation is this activation
          # after the drift check against the configurations above
          # (`standaloneActivationOf`).
          check =
            if config.caisson.drift.warn or true then
              selection.driftCheckOf {
                jq = "${pkgs.jq}/bin/jq";
                optionText = "`caisson.drift.warn`";
              } manifest
            else
              "";
          profiles =
            if selection.activatingAncestorOf manifest == null then
              [ ]
            else
              selection.profilesActivatedBy manifest config.caisson.exports.configurations;
          activationPackage = pkgs.writeTextFile {
            name = "hjem-${config.user}-activation";
            destination = "/activate";
            executable = true;
            text = ''
              #!${pkgs.runtimeShell}
              set -eu
              ${lib.getExe cli} standalone switch --config ${standaloneConfig} "$@"
            ''
            + lib.concatMapStrings (entry: "${entry.manifest.outputs.activationPackage}/activate\n") profiles;
          };
          standaloneActivationPackage = selection.standaloneActivationOf {
            inherit pkgs check;
            package = activationPackage;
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
          # Where hjem came from, as `src` was resolved.
          ecosystems.hjem = ecosystemAccountOf {
            explicit = args.ecosystemSrc or null;
            inherit manifest;
          };
          # What evalModules received: hjem's user module, the module
          # that sets the user's name, hjem's systemd module where the
          # system configuration has `utils`, the framework module of the class, the
          # modules selected from the registry and the configuration's
          # module, or the modules that `ecosystemArgs` gives in their
          # place. The modules of hjem are recorded as modules of the
          # hjem source.
          modules = final.caisson.integrations.inEcosystem {
            name = "hjem";
            inherit src;
          } (selection.evaluatedModulesOf { } args moduleList);
          outputs = {
            manifest = manifestValue;
            inherit
              manifestFile
              packages
              # hjem's CLI, which applies a manifest, built from the hjem
              # source the configuration was evaluated with.
              cli
              activationPackage
              standaloneActivationPackage
              ;
          };
        };

      # A hjem configuration is published as
      # `hjemConfigurations.<name>`, with `manifest` and `packages`,
      # which is what `hjem standalone switch --flake` evaluates, and with
      # the standalone activation of the hjem configuration as
      # `caisson.activationPackage`. Its `activate` checks for drift
      # against the configurations above, then runs
      # `hjem standalone switch` with the same manifest and packages. When a
      # configuration above the hjem configuration has an activation, it
      # then activates the profiles nested in the hjem configuration.
      # Otherwise the units that the hjem module `profile-activation` adds
      # activate them.
      # `hjem standalone switch --flake` run directly checks for no
      # drift and activates no profile.
      #
      # hjem's CLI serializes the whole value with `nix eval --json`, and
      # builds what the result refers to. An attribute set with `outPath`
      # is serialized as that string, so the activation stays out of
      # what the CLI evaluates and builds.
      exportsTo = {
        upstream.attrset = "hjemConfigurations";
        value = manifest: {
          inherit (manifest.outputs) manifest packages;
          caisson = {
            outPath = "caisson: read caisson.activationPackage";
            activationPackage = manifest.outputs.standaloneActivationPackage;
          };
        };
      };

      # What a reader of a file gets from a hjem configuration that is
      # a top configuration: `manifest` and `packages`, which `hjem standalone switch
      # --config` reads, and under `caisson` the manifest of the
      # configuration and its standalone activation, out of what the CLI
      # evaluates, as for `exportsTo`.
      topOf = manifest: {
        inherit (manifest.outputs) manifest packages;
        caisson = {
          outPath = "caisson manifest: read caisson.manifest";
          inherit manifest;
          activationPackage = manifest.outputs.standaloneActivationPackage;
        };
      };

      # A top configuration evaluated for a single system returns `topOf` that
      # evaluation result; for several, `topOf` each evaluation result,
      # by system.
      top =
        evaluations:
        let
          systems = builtins.attrNames evaluations;
        in
        if builtins.length systems == 1 then
          topOf evaluations.${builtins.head systems}
        else
          builtins.mapAttrs (_: topOf) evaluations;

      configuration =
        args:
        final.caisson.integrations.mkModuleConfiguration {
          selection = {
            class = "hjem";
            inherit args;
          };
          type = "hjem";
          # A hjem configuration is evaluated per system: it has an
          # evaluation result for each system its parent evaluates its
          # children for.
          perSystem = true;
          defaultPkgs = args.defaultPkgs or null;
          inherit exportsTo;
          # A hjem configuration is activated for its user. Its
          # identity is its manifest file; its marker is a file in the
          # directory of the user, which the hjem module
          # `activation-marker` adds to the files of the configuration.
          # The configurations with an activation nested in the hjem
          # configuration check the marker.
          activation = {
            identity = manifest: manifest.outputs.manifestFile.outPath;
            marker =
              manifest:
              "${manifest.value.config.directory}/${markerDirectory}/${final.caisson.integrations.markerFileName manifest}";
          };
          # Each evaluation result of a hjem configuration checks that
          # its manifest file builds. The build of the manifest file
          # runs `cue vet` against the schema `manifest/v3.cue` of hjem,
          # as the OS modules of hjem check the manifest they write, so
          # the check is of the category `eval`.
          checks =
            { outputs, ... }:
            {
              manifest = {
                derivation = outputs.manifestFile;
                category = "eval";
                description = "the manifest of the hjem configuration builds and passes `cue vet` against the manifest schema of hjem";
              };
            };
          evaluate = evaluate args;
        };

      # The directory, relative to the directory of the user, that holds
      # the marker of a hjem configuration.
      markerDirectory = ".local/state/caisson/markers";

      integration = final.caisson.integrations.mkIntegration {
        name = "hjem";
        class = "hjem";
        inherit top;
        /**
          Builds a hjem configuration, which describes the files and
          packages for a single user, written with the hjem user module's
          options.

          `mkConfiguration` returns a configuration, called with
          `{ name, parent }`. A parent that declares it under
          `caisson.children.hjem.<name>` finalizes it, and
          `mkTopConfiguration` finalizes it in a top configuration. When
          `configModule` is null, the config module is the configuration
          registered under the configuration name,
          `lib.caisson.configs.hjem.<name>`. A configuration with nothing
          registered under its name is refused. A top configuration whose
          `mkLib` call passes no `name` is not refused when nothing is
          registered for the integration, and has no config module.

          A hjem configuration is evaluated per system, once for each
          system that its parent evaluates its children for. It runs on
          the package set selected for it: `defaultPkgs`, else what the
          nearest configuration above selected, else the package set
          named `default`. `user` defaults to its attribute name.
          `clobberFiles` defaults to false, as in the hjem NixOS module.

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

          : The hjem flake or source tree: a function of the dependencies
            passed to `mkLib` that returns it, such as
            `dependencies: dependencies.hjem`. When it is null, the
            source resolves from the composition under the name `hjem`.

          `defaultPkgs` (Null | (AttrSet -> Pkgs); default `null`)

          : The package set that the configuration runs on: a function
            that receives the package sets available for its system, by
            package config name, and returns the set to run on. When it
            is null, the selection that the nearest configuration above
            makes applies, and the package set named `default` where none
            above selects.

          `moduleImports` (Null | (Lib -> [Module]); default `null`)

          : The selection from the `hjem` class in
            `lib.caisson.modules`, a function of the library that the
            configuration is evaluated with. It replaces the class's
            default selection, which is every entry named `default`
            followed by what the configurations above added.

          `extraModuleImports` (Null | (Lib -> [Module]); default `null`)

          : A selection added to that selection, whichever it is.

          `excludedDefaultModuleImports` (Null | (Lib -> [Module]); default `null`)

          : Registered modules removed from the class's default
            selection, matched by registry key, such as
            `lib: [ lib.caisson.modules.hjem.<name> ]`. A module that the
            default does not contain is not an error. It removes nothing
            from `moduleImports`.

          `tags` (Null | [String]; default `null`)

          : The configuration's tags, in place of its default tags.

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
            caisson.children.hjem.alice = lib.caisson.hjem.mkConfiguration { };
          }
          ```
        */
        mkConfiguration =
          {
            # The configuration's module. When absent, the configuration
            # registered under the configuration's name
            # (`lib.caisson.configs.hjem.<name>`). A configuration
            # with nothing registered under its name is refused. A
            # top configuration whose `mkLib` call passes no `name` is not
            # refused when nothing is registered for the integration,
            # and has no config module. Pass `configModule = { };` for
            # none. Further
            # modules of the class are selected with `moduleImports`,
            # from the registry.
            configModule ? null,
            # The hjem flake or source tree: a function of the
            # dependencies passed to mkLib that returns it,
            # `dependencies: dependencies.hjem`. When absent, resolved
            # from the composition's declarations.
            ecosystemSrc ? null,
            # The package set the configuration runs on: a function
            # that receives the package sets available where it is
            # declared, by package config name, each for the system the
            # configuration is evaluated for, and returns the set to run on. When
            # absent, the selection of the nearest configuration above,
            # and the set named `default` where none above selects.
            defaultPkgs ? null,
            # The selection over the hjem class of the registry. It
            # replaces the default of the class, which is every entry
            # named `default` followed by what the configurations
            # above added.
            moduleImports ? null,
            # A selection added to that selection, whichever it is.
            extraModuleImports ? null,
            # Registered modules removed from the default selection of
            # the hjem class, matched by registry key: a function of the
            # configuration's lib,
            # `lib: [ lib.caisson.modules.hjem.<name> ]`. Naming a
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
          [`mkConfiguration`](lib.md#lib.caisson.hjem.mkConfiguration)
          that also takes `ecosystemArgs`, the `evalModules` call's
          arguments, merged over the composed call last (`modules`). Its
          `specialArgs` join the special arguments that caisson supplies.
          Those are `lib`, `pkgs`, and `hjem-lib`; the user `name` when
          there is one; `osConfig` and `osOptions` inside a system
          configuration; and `utils` inside a NixOS or system-manager
          configuration whose module arguments include it. A special
          argument with one of those names is refused.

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

          : Merged over the composed `evalModules` call, last.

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
        extra = {
          inherit manifestOf;
        };
      };
    in
    {
      caisson = (prev.caisson or { }) // {
        hjem =
          let
            prevNs = (prev.caisson or { }).hjem or { };
          in
          prevNs
          // integration.namespace
          // {
            types = (prevNs.types or { }) // integration.namespace.types;
          };
      };
    };

}
