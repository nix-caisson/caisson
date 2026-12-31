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
# in the form disko's command reads: `disko.devices`, the evaluated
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

      resolveEcosystemSrc = final.caisson.integrations.resolveEcosystemSrc ecosystem;
      ecosystem = {
        name = "disko";
        context = "lib.caisson.caisson-disko";
        # A disko flake or a disko source tree holds the type library
        # at `lib/default.nix`, which reads the types under `lib/types`.
        holds = [
          "lib/default.nix"
          "lib/types/disk.nix"
        ];
      };

      # The disko source of a configuration: `explicit` when given, else
      # what the composition declares or pins under the name `disko`, as
      # recorded on `manifest`.
      ecosystemSrcOf =
        { explicit, manifest }:
        resolveEcosystemSrc {
          inherit explicit manifest;
        };

      # Where that disko source came from, from the same arguments, as
      # a manifest records it under `ecosystems.disko`.
      ecosystemAccountOf =
        { explicit, manifest }:
        final.caisson.integrations.ecosystemAccountOf ecosystem { inherit explicit manifest; };

      # disko's type library, from the disko source, over `lib`. The
      # types are built from `rootMountPoint`, the directory the mount
      # script mounts the layout under.
      diskoLibOf =
        {
          lib,
          src,
          rootMountPoint,
        }:
        import "${src}/lib" { inherit lib rootMountPoint; };

      # The option a disko configuration is evaluated against: disko's
      # devices grammar, typed by disko's type library.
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

      # The device tree as data: disko's internal attributes, whose
      # names begin with `_`, and functions left out.
      stripInternal =
        value:
        if builtins.isAttrs value then
          final.concatMapAttrs (
            name: inner:
            if final.hasPrefix "_" name || builtins.isFunction inner then
              { }
            else
              { ${name} = stripInternal inner; }
          ) value
        else if builtins.isList value then
          builtins.map stripInternal (builtins.filter (inner: !builtins.isFunction inner) value)
        else
          value;

      # The layout product of an evaluated disko configuration, from
      # its `disko.devices`, the assertions it must meet, the mount
      # point its types were built from, whether its scripts are
      # checked with shellcheck, and `pkgsBySystem`, the package set
      # its scripts are built with on each system. `context` names the
      # integration in the message of a refused layout.
      layoutOf =
        {
          context,
          devices,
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
          serializableLayout = stripInternal accepted;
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

      # The package set the scripts of a disko configuration are built
      # with, by system: for each system the configurations declared
      # where the layout is declared are evaluated for, the set the
      # package set selection that applies to the layout picks, as a
      # NixOS configuration declared there picks its set. A layout
      # nested in an evaluation result that has a system has
      # that system alone.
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
            context = "lib.caisson.${manifest.type or "caisson-disko"}";
            what = what system;
          };
        in
        final.genAttrs (manifest.systems or [ ]) (
          system:
          selection.pkgSetOf (messages system) manifest (
            selection.pkgSetsForSystem (messages system) manifest system
          )
        );

      # The checks a disko configuration declares in `caisson.checks`,
      # for each system its scripts are built for. The integration's
      # default check, `format`, is declared for those systems.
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

      # Each evaluation result of a disko configuration checks, for each
      # system, that the format script of the layout builds.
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
            context = "lib.caisson.caisson-disko.mkConfigurationWithEcosystemArgs";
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
          # disko's type library builds the devices option; it reads
          # no module list of disko.
          modules = moduleList;
          outputs = layoutOf {
            context = "lib.caisson.caisson-disko";
            inherit (evaluated.config) assertions;
            inherit rootMountPoint pkgsBySystem;
            devices = evaluated.config.disko.devices;
            checked = args.checked or false;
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
        # What these return is a configuration, an attribute set that holds
        # the integration as `type` and is called as a function of
        # `{ name, parent }` through `__functor`: the parent that declares it under
        # `caisson.children.caisson-disko.<name>` finalizes it.
        mkConfiguration =
          {
            # The disko configuration's module: `disko.devices`, and
            # the NixOS configurations installed onto the layout under
            # `caisson.children.nixos`. When absent, the
            # configuration registered under the configuration's name
            # (`lib.caisson.configs.caisson-disko.<name>`), if any.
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
            rootMountPoint ? null,
            checked ? null,
            ecosystemArgs ? null,
          }@args:
          configuration args;
        # What the upstream-compatible disko integration builds on, so
        # both integrations read disko the same way and make the same
        # layout product.
        extra = {
          # The disko source of a configuration: `explicit` when given,
          # else what the composition declares or pins under the name
          # `disko`, as recorded on `manifest`; refused when it is no
          # disko source.
          inherit ecosystemSrcOf;
          # Where that disko source came from, from the same arguments.
          inherit ecosystemAccountOf;
          # disko's type library from `{ lib, src, rootMountPoint }`.
          inherit diskoLibOf;
          # The module declaring `disko.devices`, for a type library.
          inherit devicesOptions;
          # The layout product of an evaluated layout.
          inherit layoutOf;
          # The package set the scripts of a layout are built with, by
          # system, from `{ lib, manifest }`.
          inherit pkgsBySystemOf;
          # The checks an evaluated layout declares, by system, from
          # `{ lib, evaluated, systems }`.
          inherit checkDeclarationsOf;
          # The default check of a layout, `format`.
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
