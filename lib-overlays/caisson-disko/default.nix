# SPDX-License-Identifier: MIT
#
# The caisson-disko integration, the native disko integration: it owns
# the `caisson-disko` class. A disko configuration is a disk layout: a
# module of that class with `disko.devices`, disko's grammar for the
# disks, typed with disko's type library. It declares the NixOS
# configurations installed onto the layout the way any configuration
# declares NixOS configurations, under `caisson.children.nixos`,
# and it may declare none: a data array, a removable disk.
#
# The evaluation is an `evalModules` call of caisson over that option, the
# framework modules, the selection and the configuration's module. It
# runs on the composed library, with the type library built from the
# disko source the composition declares. Its outputs are the layout
# product: the device tree as data, the NixOS settings the devices
# produce (`fileSystems`, `boot`, `swapDevices`), and, by system, the
# scripts that format, mount and destroy the disks, built with the
# package set selected for the layout on that system. The class also
# declares `assertions`, which a module of the class uses to refuse a
# layout; every output fails with the messages of the assertions that
# do not hold. The default check of the integration, `format`, builds
# the format script for each system.
#
# The default module of the class adds caisson's `caisson-disko-layout`
# NixOS module to the NixOS configurations nested in the layout.
# That module gives a NixOS configuration the layout's `fileSystems`,
# `boot` and `swapDevices`, and nothing of disko itself: a NixOS
# configuration nested in a caisson-disko configuration carries no disko
# module, so the scripts that format and destroy the disks are not
# reachable from it. They are outputs of the layout alone.
#
# A disko configuration is published as `diskoConfigurations.<name>`,
# in the form disko's command evaluates: `disko.devices`, the evaluated
# device tree with disko's internal attributes left out.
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

      # A configuration's disko ecosystem, whose refusals name its
      # manifest's integration: caisson-disko, or disko, which takes
      # disko through this integration.
      ecosystemOf = manifest: ecosystem // { context = "caisson.${manifest.type or "caisson-disko"}"; };
      ecosystem = {
        name = "disko";
        context = "caisson.caisson-disko";
        # A disko flake or a disko source tree holds the type library
        # at `lib/default.nix`, which imports the types under `lib/types`.
        holds = [
          "lib/default.nix"
          "lib/types/disk.nix"
        ];
      };

      /**
        The disko source of a configuration, a disko flake or source
        tree, checked to hold the disko type library.

        The source is `explicit` when it is given. Otherwise it is what
        the composition declares or pins under the name `disko`, as
        `manifest` records it.

        # Inputs

        Takes an attribute set with these attributes:

        `explicit` (Null | (AttrSet -> AttrSet); _required_)

        : The configuration's `ecosystemSrc` selection, or null.

        `manifest` (AttrSet; _required_)

        : The configuration's manifest.

        # Type

        ```
        ecosystemSrcOf ::
          {
            explicit :: Null | (AttrSet -> AttrSet);
            manifest :: AttrSet;
          }
          -> AttrSet
        ```
      */
      ecosystemSrcOf =
        { explicit, manifest }:
        final.caisson.integrations.resolveEcosystemSrc (ecosystemOf manifest) {
          inherit explicit manifest;
        };

      /**
        Where the disko source of a configuration came from, as a
        manifest records it under `ecosystems.disko`. It takes the
        arguments of
        [`ecosystemSrcOf`](lib.md#lib.caisson.caisson-disko.ecosystemSrcOf).

        # Inputs

        Takes an attribute set with these attributes:

        `explicit` (Null | (AttrSet -> AttrSet); _required_)

        : The configuration's `ecosystemSrc` selection, or null.

        `manifest` (AttrSet; _required_)

        : The configuration's manifest.

        # Type

        ```
        ecosystemAccountOf ::
          {
            explicit :: Null | (AttrSet -> AttrSet);
            manifest :: AttrSet;
          }
          -> AttrSet
        ```
      */
      ecosystemAccountOf =
        { explicit, manifest }:
        final.caisson.integrations.ecosystemAccountOf (ecosystemOf manifest) {
          inherit explicit manifest;
        };

      /**
        The disko type library, built from a disko source over a
        library.

        # Inputs

        Takes an attribute set with these attributes:

        `lib` (Lib; _required_)

        : The library the types are built over.

        `src` (AttrSet; _required_)

        : The disko source.

        `rootMountPoint` (String; _required_)

        : The directory that the mount script mounts the layout under.

        # Type

        ```
        diskoLibOf ::
          {
            lib :: Lib;
            src :: AttrSet;
            rootMountPoint :: String;
          }
          -> AttrSet
        ```
      */
      diskoLibOf =
        {
          lib,
          src,
          rootMountPoint,
        }:
        import "${src}/lib" { inherit lib rootMountPoint; };

      /**
        The module that declares `disko.devices`, the option a disko
        configuration is evaluated against. Its type is the disko
        devices grammar from a disko type library.

        # Inputs

        `diskoLib`

        : The disko type library, as
          [`diskoLibOf`](lib.md#lib.caisson.caisson-disko.diskoLibOf)
          returns it.

        # Type

        ```
        devicesOptions :: AttrSet -> Module
        ```
      */
      devicesOptions =
        diskoLib:
        { lib, ... }:
        {
          options.disko.devices = lib.mkOption {
            type = diskoLib.toplevel;
            default = { };
            description = "The disk layout, in disko's devices grammar.";
          };
        };

      # The assertions of the class: a module of the class adds one to
      # refuse a layout, with a message saying why.
      assertionsOptions =
        { lib, ... }:
        {
          options.assertions = lib.mkOption {
            type = lib.types.listOf (
              lib.types.submodule {
                options = {
                  assertion = lib.mkOption {
                    type = lib.types.bool;
                    description = "Whether the layout is accepted.";
                  };
                  message = lib.mkOption {
                    type = lib.types.str;
                    description = "Why the layout is refused, when `assertion` is false.";
                  };
                };
              }
            );
            default = [ ];
            description = ''
              Conditions the layout must meet. Every output of the disko
              configuration fails with the message of each assertion that
              is false.
            '';
          };
        };

      # The device tree as data, walked with the types of disko's
      # devices grammar. The options of a disko type whose names begin
      # with `_` (disko's internal options) and functions are left out.
      # Every name under an `attrsOf`, such as a disk or a partition,
      # is kept, except the dataset `__root` of a zpool: disko's zpool
      # type defines that dataset from the options of the pool, so a
      # layout that holds it defines it twice. `types` is disko's type
      # library, `diskoLib.types`, which names the type of a `subType`
      # value by its `type`.
      dataOf =
        types: type: value:
        let
          recurse = dataOf types;
          inner = type.nestedTypes.elemType or null;
          notFunction = v: !builtins.isFunction v;
        in
        if type.name == "submodule" then
          let
            declared = type.getSubOptions [ ];
            data = final.concatMapAttrs (
              name: v:
              let
                option = declared.${name} or null;
                isOption = builtins.isAttrs option && (option._type or null) == "option";
              in
              if isOption && final.hasPrefix "_" name || builtins.isFunction v then
                { }
              else
                { ${name} = if isOption then recurse option.type v else v; }
            ) value;
          in
          if (value.type or null) == "zpool" && data ? datasets then
            data // { datasets = builtins.removeAttrs data.datasets [ "__root" ]; }
          else
            data
        else if type.name == "subType" then
          recurse types.${value.type} value
        else if
          builtins.elem type.name [
            "attrsOf"
            "lazyAttrsOf"
          ]
        then
          builtins.mapAttrs (_: recurse inner) (final.filterAttrs (_: notFunction) value)
        else if type.name == "listOf" then
          builtins.map (recurse inner) (builtins.filter notFunction value)
        else if type.name == "nullOr" then
          if value == null then null else recurse inner value
        else
          value;

      /**
        The outputs of an evaluated disk layout.

        A layout with an assertion that is false is refused, and each
        output but `rootMountPoint` then fails with the messages of
        those assertions. The outputs are:

        - `serializableLayout`, the device tree as data, without the
          options of disko's types whose names begin with `_` and
          without functions. The names of disks, partitions, and other
          devices are kept, whatever they begin with. The dataset
          `__root` of a zpool, which disko's zpool type defines from
          the options of the pool, is left out;
        - `layoutHash`, the sha256 of `serializableLayout` as JSON,
          which identifies the disks that the layout describes;
        - `nixosConfig`, the NixOS settings that the devices produce
          (`fileSystems`, `boot`, and `swapDevices`), each a definition
          for a NixOS option;
        - `meta`, the disko record of which device depends on which;
        - `scripts`, by system, the scripts that disko makes from the
          layout: `format`, `mount`, `unmount`, `destroy`,
          `formatMount`, `destroyFormatMount`, and each of them without
          its dependencies (`formatNoDeps` and so on);
        - `packages`, by system, the packages that the scripts run;
        - `rootMountPoint`, the directory that the mount script mounts
          the layout under.

        # Inputs

        Takes an attribute set with these attributes:

        `context` (String; _required_)

        : The integration that the message of a refused layout names.

        `devices` (AttrSet; _required_)

        : The evaluated `disko.devices`.

        `diskoLib` (AttrSet; _required_)

        : The disko type library the devices were evaluated with, as
          [`diskoLibOf`](lib.md#lib.caisson.caisson-disko.diskoLibOf)
          returns it.

        `assertions` ([{ assertion :: Bool; message :: String; }]; _required_)

        : The assertions the layout must meet.

        `rootMountPoint` (String; _required_)

        : The directory that the types of the layout were built for.

        `checked` (Bool; _required_)

        : Whether the scripts are checked with shellcheck when they are
          built.

        `pkgsBySystem` (AttrSet; _required_)

        : The package set that the scripts are built with, by system.

        # Type

        ```
        layoutOf ::
          {
            context :: String;
            devices :: AttrSet;
            diskoLib :: AttrSet;
            assertions :: [{ assertion :: Bool; message :: String; }];
            rootMountPoint :: String;
            checked :: Bool;
            pkgsBySystem :: AttrSet;
          }
          -> AttrSet
        ```
      */
      layoutOf =
        {
          context,
          devices,
          diskoLib,
          assertions,
          rootMountPoint,
          checked,
          pkgsBySystem,
        }:
        let
          failed = builtins.map (assertion: assertion.message) (
            builtins.filter (assertion: !assertion.assertion) assertions
          );
          accepted =
            if failed == [ ] then
              devices
            else
              throw ''
                ${context}: the layout is refused:
                ${builtins.concatStringsSep "\n" (builtins.map (message: "- ${message}") failed)}
              '';
          serializableLayout = dataOf diskoLib.types diskoLib.toplevel accepted;
        in
        {
          inherit serializableLayout rootMountPoint;
          # The identity of the layout: the hash of the device tree as
          # data, so two evaluations that lower to the same disks have
          # the same hash.
          layoutHash = builtins.hashString "sha256" (builtins.toJSON serializableLayout);
          # The NixOS settings the devices produce, `fileSystems`,
          # `boot` and `swapDevices`, each a definition for a NixOS
          # option, which may be built with `mkMerge` or `mkIf`.
          nixosConfig = accepted._config;
          # disko's record of which device depends on which.
          meta = accepted._meta;
          # The packages the scripts run, by system.
          packages = builtins.mapAttrs (_: pkgs: accepted._packages pkgs) pkgsBySystem;
          # The scripts disko makes from the layout, by system:
          # `format`, `mount`, `unmount`, `destroy`, `formatMount`,
          # `destroyFormatMount`, and each of them without its
          # dependencies (`formatNoDeps` and so on).
          scripts = builtins.mapAttrs (_: pkgs: accepted._scripts { inherit pkgs checked; }) pkgsBySystem;
        };

      /**
        The package set that the scripts of a disk layout are built
        with, by system.

        The systems are those that the configurations declared beside
        the layout are evaluated for. A layout nested in an evaluation
        result that has a system has that system alone. On each
        system, the set is the one that the package set selection for
        the layout picks, as a NixOS configuration declared there picks
        its set: the set that `defaultPkgs` selects where the layout is
        constructed, else what the nearest configuration above
        selected, else the package set named `default`.

        # Inputs

        Takes an attribute set with these attributes:

        `lib` (Lib; _required_)

        : The library the layout is evaluated with.

        `manifest` (AttrSet; _required_)

        : The manifest of the layout.

        # Type

        ```
        pkgsBySystemOf :: { lib :: Lib; manifest :: AttrSet; } -> AttrSet
        ```
      */
      pkgsBySystemOf =
        { lib, manifest }:
        let
          selection = lib.caisson.integrations;
          name = manifest.name or null;
          what =
            system:
            if name != null then
              "the disko configuration `${name}` for ${system}"
            else
              "this disko configuration for ${system}";
          messages = system: {
            context = "caisson.${manifest.type or "caisson-disko"}";
            what = what system;
          };
        in
        final.genAttrs (manifest.systems or [ ]) (
          system:
          selection.pkgSetOf (messages system) manifest (
            selection.pkgSetsForSystem (messages system) manifest system
          )
        );

      /**
        The checks that an evaluated disk layout declares in
        `caisson.checks`, the same for each system that its scripts are
        built for.

        # Inputs

        Takes an attribute set with these attributes:

        `lib` (Lib; _required_)

        : The library the layout is evaluated with.

        `evaluated` (AttrSet; _required_)

        : The evaluated layout, with its `options` and `config`.

        `systems` ([String]; _required_)

        : The systems that the scripts are built for.

        # Type

        ```
        checkDeclarationsOf ::
          {
            lib :: Lib;
            evaluated :: AttrSet;
            systems :: [String];
          }
          -> AttrSet
        ```
      */
      checkDeclarationsOf =
        {
          lib,
          evaluated,
          systems,
        }:
        let
          declared = lib.caisson.integrations.checkDeclarationsOf {
            option = evaluated.options.caisson.checks;
            value = evaluated.config.caisson.checks;
          };
        in
        final.genAttrs systems (_: declared);

      /**
        The default check of a disk layout, `format`, in the `build`
        category. It builds the format script of the layout on a
        system. A layout turns it off with
        `caisson.checks.format.enable = false`.

        # Inputs

        Takes an attribute set with these attributes, and ignores any
        other:

        `outputs` (AttrSet; _required_)

        : The outputs of the layout, as
          [`layoutOf`](lib.md#lib.caisson.caisson-disko.layoutOf)
          returns them.

        `system` (String; _required_)

        : The system to build the script on.

        # Type

        ```
        checks :: { outputs :: AttrSet; system :: String; ... } -> AttrSet
        ```
      */
      checks =
        { outputs, system, ... }:
        {
          format = {
            derivation = outputs.scripts.${system}.format;
            category = "build";
            description = "the format script of the disk layout, which disko's command runs, builds";
          };
        };

      # The evaluator's call, on the lib the configuration is evaluated with:
      # the devices option and the assertions, the framework modules of
      # the class, the selection and the configuration's module, with
      # the composed library as the `lib` special argument.
      # `ecosystemArgs`, which only the pattern of the
      # `WithEcosystemArgs` variant admits, is merged over the call last.
      evaluate =
        args:
        { lib, manifest }:
        let
          selection = lib.caisson.integrations;
          src = ecosystemSrcOf {
            explicit = args.ecosystemSrc or null;
            inherit manifest;
          };
          rootMountPoint = if (args.rootMountPoint or null) != null then args.rootMountPoint else "/mnt";
          diskoLib = diskoLibOf { inherit lib src rootMountPoint; };
          pkgsBySystem = pkgsBySystemOf { inherit lib manifest; };
          registry = lib.caisson.modules.caisson-disko or { };
          frameworkModules = selection.frameworkModules "caisson-disko" registry;
          moduleImports = selection.moduleImportsOf "caisson-disko" { inherit lib manifest; } args;

          # The configuration's module: the module passed, else the
          # configuration registered under the configuration's name
          # (`configs/caisson-disko/<name>`).
          name = manifest.name or null;
          configModule = selection.configModuleOf {
            inherit lib name;
            integration = "caisson-disko";
            configModule = args.configModule or null;
          };

          moduleList = [
            (selection.caissonModule {
              key = "caisson.caisson-disko.devicesOptions";
              file = "caisson-caisson-disko:devicesOptions";
              module = devicesOptions diskoLib;
            })
            (selection.caissonModule {
              key = "caisson.caisson-disko.assertionsOptions";
              file = "caisson-caisson-disko:assertionsOptions";
              module = assertionsOptions;
            })
          ]
          ++ frameworkModules
          ++ moduleImports registry
          ++ (if configModule == null then [ ] else [ configModule ]);

          deferred = final.caisson.integrations.deferOptionCheck manifest evaluation;
          evaluated = deferred.value;
          # The special arguments, and the module that refuses the
          # configuration where they name one caisson supplies.
          special = selection.ecosystemSpecialArgsOf {
            context = "caisson.caisson-disko";
          } { inherit lib; } args;
          evaluation = lib.evalModules (
            {
              class = "caisson-disko";
              specialArgs = special.value;
              modules = moduleList ++ special.modules;
            }
            // selection.ecosystemArgsBeside { } args
          );
        in
        {
          inherit (deferred)
            value
            config
            options
            graph
            confirm
            ;
          # Where disko came from, as `src` was resolved.
          ecosystems.disko = ecosystemAccountOf {
            explicit = args.ecosystemSrc or null;
            inherit manifest;
          };
          # What evalModules received: the devices option and the
          # assertions, the framework module of the class, the modules
          # selected from the registry and the configuration's module.
          # disko's type library builds the devices option; it imports
          # no module list of disko. Where `ecosystemArgs` holds
          # `modules`, evalModules received that list.
          modules = final.caisson.integrations.evaluatedModulesOf { } args moduleList;
          outputs = layoutOf {
            context = "caisson.caisson-disko";
            inherit (evaluated.config) assertions;
            inherit rootMountPoint pkgsBySystem diskoLib;
            devices = evaluated.config.disko.devices;
            checked = if (args.checked or null) == null then false else args.checked;
          };
          checkDeclarations = checkDeclarationsOf {
            inherit lib;
            evaluated = deferred;
            systems = builtins.attrNames pkgsBySystem;
          };
        };

      # A disko configuration is published as
      # `diskoConfigurations.<name>`, which the disko command evaluates
      # itself: `disko.devices`, the device tree as data.
      exportsTo = {
        value = manifest: { disko.devices = manifest.outputs.serializableLayout; };
        upstream.attrset = "diskoConfigurations";
      };

      configuration =
        args:
        final.caisson.integrations.mkModuleConfiguration {
          selection = {
            class = "caisson-disko";
            inherit args;
          };
          type = "caisson-disko";
          defaultPkgs = args.defaultPkgs or null;
          inherit exportsTo checks;
          evaluate = evaluate args;
        };

      integration = final.caisson.integrations.mkIntegration {
        name = "caisson-disko";
        class = "caisson-disko";
        /**
          Builds a disko configuration in caisson's form: a disk layout
          with the NixOS configurations installed onto it nested under
          `caisson.children.nixos`.

          The result is a configuration, called with `{ name, parent }`.
          The configuration that declares it under
          `caisson.children.caisson-disko.<name>` finalizes it.

          # Inputs

          Takes an attribute set with these attributes:

          `configModule` (Null | Module; default `null`)

          : The disko configuration's module: `disko.devices`, and the
            NixOS configurations installed onto the layout under
            `caisson.children.nixos`. When null, the configuration
            registered under its name in `configs/caisson-disko`. A
            configuration with nothing registered under its name is
            refused. Pass `configModule = { };` for none.

          `defaultPkgs` (Null | (AttrSet -> AttrSet); default `null`)

          : The package set selection for the scripts of the layout on
            each system, and for the NixOS configurations nested in the
            layout: a function that receives the package sets available
            for a system, by package config name, and returns the set
            to run on. When null, the selection of the nearest
            configuration above applies, and the package set named
            `default` where none above selects.

          `ecosystemSrc` (Null | (AttrSet -> AttrSet); default `null`)

          : The disko source, a disko flake or source tree, as a
            function of the dependencies passed to `mkLib`, such as
            `dependencies: dependencies.disko`. When null, it is
            resolved from the composition.

          `moduleImports` (Null | (Lib -> [Module]); default `null`)

          : The selection from the `caisson-disko` class of
            `lib.caisson.modules`, as a function of the library that
            the configuration is evaluated with. It replaces the
            default selection, which is every entry named `default`
            followed by what the configurations above add.

          `extraModuleImports` (Null | (Lib -> [Module]); default `null`)

          : Modules added to the selection, whichever it is.

          `excludedDefaultModuleImports` (Null | (Lib -> [Module]); default `null`)

          : Registered modules removed from the default selection,
            matched by registry key, such as
            `lib: [ lib.caisson.modules.caisson-disko.<name> ]`. A
            module that the default does not hold is not an error. It
            removes no module beside `moduleImports`.

          `tags` (Null | [String]; default `null`)

          : The tags of the configuration, in place of its default
            tags.

          `extraTags` (Null | [String]; default `null`)

          : Tags added to the tags, whichever apply.

          `excludedDefaultTags` (Null | [String]; default `null`)

          : Tags removed from the default tags. It removes no tag
            beside `tags`.

          `rootMountPoint` (Null | String; default `null`)

          : The directory that the mount script mounts the layout
            under. When null, `/mnt`.

          `checked` (Null | Bool; default `null`)

          : Whether the scripts are checked with shellcheck when they
            are built. When null, they are not.

          # Type

          ```
          mkConfiguration ::
            {
              configModule? :: Null | Module;
              defaultPkgs? :: Null | (AttrSet -> AttrSet);
              ecosystemSrc? :: Null | (AttrSet -> AttrSet);
              moduleImports? :: Null | (Lib -> [Module]);
              extraModuleImports? :: Null | (Lib -> [Module]);
              excludedDefaultModuleImports? :: Null | (Lib -> [Module]);
              tags? :: Null | [String];
              extraTags? :: Null | [String];
              excludedDefaultTags? :: Null | [String];
              rootMountPoint? :: Null | String;
              checked? :: Null | Bool;
            }
            -> Configuration
          ```
        */
        mkConfiguration =
          {
            # The disko configuration's module: `disko.devices`, and
            # the NixOS configurations installed onto the layout under
            # `caisson.children.nixos`. When absent, the
            # configuration registered under the configuration's name
            # (`lib.caisson.configs.caisson-disko.<name>`). A
            # configuration with nothing registered under its name is
            # refused. Pass `configModule = { };` for none.
            # Further modules of the class are selected with
            # `moduleImports`, from the registry.
            configModule ? null,
            # The package set the layout's scripts are built with on
            # each system, and the set the child configurations of
            # this configuration run on: a function that receives
            # the package sets available for a system, by package config
            # name, and returns the set to run on. When absent, the
            # selection of the nearest configuration above, and the set
            # named `default` where none above selects.
            defaultPkgs ? null,
            # The disko source, a disko flake or source tree: a function
            # of the dependencies passed to mkLib that returns it,
            # `dependencies: dependencies.disko`. When absent, resolved
            # from the composition's declarations.
            ecosystemSrc ? null,
            # The selection over the caisson-disko class of the
            # registry. It replaces the default of the class, which is
            # every entry named `default` followed by what the
            # configurations above added.
            moduleImports ? null,
            # A selection added to that selection, whichever it is.
            extraModuleImports ? null,
            # Registered modules removed from the default selection of
            # the caisson-disko class, matched by registry key: a
            # function of the configuration's lib,
            # `lib: [ lib.caisson.modules.caisson-disko.<name> ]`.
            # Naming a module the default does not hold is not an
            # error. It does not remove a module beside `moduleImports`.
            excludedDefaultModuleImports ? null,
            # The tags of the configuration, a list of strings, in place
            # of its default tags.
            tags ? null,
            # Tags added to the tags, whichever apply.
            extraTags ? null,
            # Tags removed from the default tags. It does not remove a tag beside
            # `tags`.
            excludedDefaultTags ? null,
            # The directory the mount script mounts the layout under;
            # "/mnt" when absent.
            rootMountPoint ? null,
            # Whether the scripts are checked with shellcheck when they
            # are built; false when absent.
            checked ? null,
          }@args:
          configuration args;
        /**
          [`mkConfiguration`](lib.md#lib.caisson.caisson-disko.mkConfiguration)
          with `ecosystemArgs`, which is merged over the `evalModules`
          call last. Its `specialArgs` join the special argument that
          caisson supplies, `lib`, which it may not name.

          # Inputs

          Takes an attribute set with the attributes of
          `mkConfiguration`, and `ecosystemArgs`:

          `configModule` (Null | Module; default `null`)

          : As for `mkConfiguration`.

          `defaultPkgs` (Null | (AttrSet -> AttrSet); default `null`)

          : As for `mkConfiguration`.

          `ecosystemSrc` (Null | (AttrSet -> AttrSet); default `null`)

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

          `rootMountPoint` (Null | String; default `null`)

          : As for `mkConfiguration`.

          `checked` (Null | Bool; default `null`)

          : As for `mkConfiguration`.

          `ecosystemArgs` (Null | AttrSet; default `null`)

          : The arguments of the `evalModules` call, merged over the
            call that caisson composes.

          # Type

          ```
          mkConfigurationWithEcosystemArgs ::
            {
              configModule? :: Null | Module;
              defaultPkgs? :: Null | (AttrSet -> AttrSet);
              ecosystemSrc? :: Null | (AttrSet -> AttrSet);
              moduleImports? :: Null | (Lib -> [Module]);
              extraModuleImports? :: Null | (Lib -> [Module]);
              excludedDefaultModuleImports? :: Null | (Lib -> [Module]);
              tags? :: Null | [String];
              extraTags? :: Null | [String];
              excludedDefaultTags? :: Null | [String];
              rootMountPoint? :: Null | String;
              checked? :: Null | Bool;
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
            rootMountPoint ? null,
            checked ? null,
            ecosystemArgs ? null,
          }@args:
          configuration args;
        # What the upstream-compatible disko integration builds on, so
        # both integrations take disko the same way and make the same
        # layout product.
        extra = {
          inherit ecosystemSrcOf;
          inherit ecosystemAccountOf;
          inherit diskoLibOf;
          inherit devicesOptions;
          inherit layoutOf;
          inherit pkgsBySystemOf;
          inherit checkDeclarationsOf;
          inherit checks;
          # How a disko configuration is published: as
          # `diskoConfigurations.<name>`.
          inherit exportsTo;
        };
      };
    in
    {
      caisson = (prev.caisson or { }) // {
        caisson-disko =
          let
            prevNs = (prev.caisson or { }).caisson-disko or { };
          in
          prevNs
          // integration.namespace
          // {
            types = (prevNs.types or { }) // integration.namespace.types;
          };
      };
    };

}
