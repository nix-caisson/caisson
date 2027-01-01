# SPDX-License-Identifier: MIT
#
# The nixidy integration: it owns the `nixidy` class, the class of
# nixidy's modules. A nixidy configuration is an environment of Argo CD
# applications, written as nixidy modules (`applications.*`,
# `nixidy.target`). It is evaluated per system, once for each system its parent
# evaluates its children for, on the package set selected for it.
#
# caisson evaluates it with nixidy's `mkEnv`, the function the
# nixidy flake publishes as `lib.mkEnv`. `mkEnv` runs the module system
# of the library it is given, here the composed library, and gives the
# modules nixidy's library extended by its `libOverlay`, here the
# namespaces of the composed library that nixidy's library does not
# have, such as `caisson`. nixidy returns the evaluated configuration
# and its packages but not its options, so caisson passes the options
# under `caisson` through the configuration, as `_caissonOptions`.
#
# The outputs are nixidy's packages: `environmentPackage`, the
# rendered manifests, `activationPackage` and `bootstrapPackage`. A
# configuration is published as `nixidyEnvs.<system>.<name>`, which the
# nixidy CLI evaluates.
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
      context = "caisson.nixidy";

      resolveEcosystemSrc = final.caisson.integrations.resolveEcosystemSrc ecosystem;
      ecosystemAccountOf = final.caisson.integrations.ecosystemAccountOf ecosystem;
      ecosystem = {
        name = "nixidy";
        context = "caisson.nixidy";
        # The nixidy flake publishes `lib.mkEnv`.
        holds = [ ];
        publishes = [
          [
            "lib"
            "mkEnv"
          ]
        ];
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
              "the nixidy configuration `${name}` for ${system}"
            else
              "this nixidy configuration for ${system}";

          pkgSets = selection.pkgSetsForSystem { inherit context what; } manifest system;
          pkgs = selection.pkgSetOf { inherit context what; } manifest pkgSets;

          registry = lib.caisson.modules.nixidy or { };
          frameworkModules = selection.frameworkModules "nixidy" registry;
          moduleImports = selection.moduleImportsOf "nixidy" { inherit lib manifest; } args;

          # The configuration's module: the module passed, else the
          # configuration registered under the configuration's name
          # (`configs/nixidy/<name>`).
          configModule = selection.configModuleOf {
            inherit lib name;
            integration = "nixidy";
            configModule = args.configModule or null;
          };

          # `mkEnv` returns the `config` of its evaluation and not its
          # options. This module passes caisson's options through that
          # `config`, as `_caissonOptions`.
          optionsModule = selection.caissonModule {
            key = "caisson.nixidy.options";
            file = "caisson-nixidy:options";
            module =
              { lib, options, ... }:
              {
                _file = "caisson-nixidy:options";
                options._caissonOptions = lib.mkOption {
                  type = lib.types.raw;
                  internal = true;
                  readOnly = true;
                  description = "The options under `caisson`, which caisson evaluates.";
                };
                config._caissonOptions = options.caisson;
              };
          };

          # The environment of a nixidy configuration is the name it is
          # declared under, and its manifests are written under
          # `./manifests/<name>` of the target repository, as the
          # `mkEnvs` of nixidy sets them for each of its `envs`, at the
          # priority of `mkDefault`. A module of the configuration may
          # set others. A nixidy configuration nested in another
          # configuration takes the name it is declared under there,
          # not the name it is published under. A top configuration is
          # declared under no name: the name it holds is the name of
          # the composition, and it keeps the defaults of nixidy.
          declaredUnderAName = name != null && (manifest.parent.parent.type or "lib") != "lib";
          envModule = selection.caissonModule {
            key = "caisson.nixidy.env";
            file = "caisson-nixidy:env";
            module =
              { lib, ... }:
              {
                _file = "caisson-nixidy:env";
                nixidy.env = lib.mkDefault name;
                nixidy.target.rootPath = lib.mkDefault "./manifests/${name}";
              };
          };

          # A module that states a class other than `nixidy`. `mkEnv`
          # evaluates the modules without a class, so caisson checks the
          # class that each module it hands `mkEnv` states, as the
          # module system checks it for an evaluation with a class.
          classChecked =
            module:
            let
              stated = selection.classOfModule module;
            in
            if stated == null || stated == "nixidy" then
              module
            else
              selection.refusalModule ''
                caisson.nixidy: the module `${module._file or "<unknown-file>"}` (class: "${stated}")
                cannot be imported into a configuration of the class "nixidy".
              '';

          moduleList =
            (if declaredUnderAName then [ envModule ] else [ ])
            ++ frameworkModules
            ++ builtins.map classChecked (
              moduleImports registry ++ (if configModule == null then [ ] else [ configModule ])
            )
            ++ [ optionsModule ];

          # `mkEnv` returns the `config` of its evaluation, which
          # checks the definitions of the modules whenever it is forced, and
          # not the evaluation. `value` is what it returns for the
          # modules of the configuration, and caisson takes the options
          # under `caisson` from what it returns with the check off
          # (`deferOptionCheckOf`). A misspelled option or a failed
          # assertion fails `value` where it is forced.
          #
          # nixidy evaluates the modules on a library built from the
          # library of the package set it is given (`pkgs.lib`), and
          # gives the modules that set as the special argument `pkgs`.
          # The call with the check off gives it the library of the
          # composition in a placeholder set (`pkgSetPlaceholderWithLib`),
          # and gives the modules the package set of the call as the
          # special argument `pkgs`, so caisson evaluates the options of the
          # configuration without the package set, and a package set
          # selection that fails fails `value` where it is forced.
          deferred = selection.deferOptionCheckOf manifest (
            extra:
            if extra == [ ] then
              mkEnv [ ]
            else
              src.lib.mkEnv (
                mkEnvArgs extra
                // {
                  pkgs = selection.pkgSetPlaceholderWithLib lib;
                  extraSpecialArgs = (mkEnvArgs extra).extraSpecialArgs // {
                    inherit (mkEnvArgs [ ]) pkgs;
                  };
                }
              )
          );
          # The special arguments, and the module that refuses the
          # configuration where they name one caisson supplies.
          special =
            selection.ecosystemSpecialArgsOf
              {
                context = "caisson.nixidy";
                attr = "extraSpecialArgs";
              }
              {
                inherit lib pkgs;
                _class = "nixidy";
              }
              args;
          value = deferred.checked;
          mkEnv = extra: src.lib.mkEnv (mkEnvArgs extra);
          mkEnvArgs =
            extra:
            (
              {
                inherit pkgs lib;
                modules = moduleList ++ special.modules ++ extra;
                # `mkEnv` evaluates the modules without a class, so
                # `_class` among the special arguments gives the modules
                # the class of the integration as `_class`, and caisson
                # checks the classes that the modules state
                # (`classChecked`). nixidy
                # gives its modules `lib`, which it builds from the
                # nixidy library and `libOverlay`, and `pkgs`, the set
                # `mkEnv` is given, so caisson refuses those two names
                # and does not pass them.
                extraSpecialArgs = builtins.removeAttrs special.value [
                  "lib"
                  "pkgs"
                ];
                # The namespaces of the composed library that nixidy's
                # library does not have.
                libOverlay = _self: super: builtins.removeAttrs lib (builtins.attrNames super);
              }
              // selection.ecosystemArgsBeside { attr = "extraSpecialArgs"; } args
            );
        in
        {
          inherit value;
          # Where nixidy came from, as `src` was resolved.
          ecosystems.nixidy = ecosystemAccountOf {
            explicit = args.ecosystemSrc or null;
            inherit manifest;
          };
          # What `mkEnv` received: the modules of the composition,
          # then nixidy's module list. `mkEnv` appends nixidy's module
          # list after the modules it is given.
          modules = moduleList ++ [
            (final.caisson.integrations.ecosystemUnit {
              key = "nixidy";
              project = "nixidy";
              file = "modules/modules.nix";
            })
          ];
          outputs = {
            inherit (value) environmentPackage activationPackage bootstrapPackage;
          };
          inherit (deferred.unchecked) config;
          options.caisson = deferred.unchecked.config._caissonOptions;
          # The entry point returns no import graph of the modules, and
          # taking one from `value` would force the package set.
          graph = null;
          # nixidy checks the definitions and the assertions of the
          # configuration where a package of what `mkEnv` returns is
          # forced, so the checks of the configuration force one.
          confirm = builtins.seq value.environmentPackage;
        };

      # A nixidy configuration is published as
      # `nixidyEnvs.<system>.<name>`, which the nixidy CLI evaluates.
      exportsTo = {
        value = manifest: manifest.value;
        upstream = {
          attrset = "nixidyEnvs";
          bySystem = true;
        };
      };

      configuration =
        args:
        final.caisson.integrations.mkModuleConfiguration {
          selection = {
            class = "nixidy";
            inherit args;
          };
          type = "nixidy";
          # A nixidy configuration is evaluated per system: it has an
          # evaluation result for each system its parent evaluates its
          # children for.
          perSystem = true;
          defaultPkgs = args.defaultPkgs or null;
          inherit exportsTo;
          # Each evaluation result of a nixidy configuration checks that
          # its environment, the rendered manifests the nixidy CLI
          # writes to the target repository, builds.
          checks =
            { outputs, ... }:
            {
              environment = {
                derivation = outputs.environmentPackage;
                category = "build";
                description = "the rendered manifests of the nixidy configuration build";
              };
            };
          evaluate = evaluate args;
        };

      integration = final.caisson.integrations.mkIntegration {
        name = "nixidy";
        class = "nixidy";
        # A nixidy configuration that is the top configuration, as a tool uses it: the
        # evaluation result, or the evaluation results by system where
        # the composition declares several systems.
        top = final.caisson.integrations.topValue;
        /**
          Builds a nixidy configuration, an Argo CD environment written
          as modules of the `nixidy` class.

          The result is a configuration, called with `{ name, parent }`.
          The configuration that declares it under
          `caisson.children.nixidy.<name>` finalizes it, and
          `mkTopConfiguration` finalizes it in a top configuration.

          # Inputs

          Takes an attribute set with these attributes:

          `configModule` (Null | Module; default `null`)

          : The configuration's module. When null, the configuration
            registered under its name in `configs/nixidy`. A
            configuration with nothing registered under its name is
            refused. A top configuration whose `mkLib` call passes no `name` is
            not refused when nothing is registered for the integration,
            and has no config module. Pass `configModule = { };` for
            none.

          `ecosystemSrc` (Null | (AttrSet -> AttrSet); default `null`)

          : The nixidy flake, as a function of the dependencies passed
            to `mkLib`, such as `dependencies: dependencies.nixidy`.
            When null, it is resolved from the composition under the
            name `nixidy`.

          `defaultPkgs` (Null | (AttrSet -> AttrSet); default `null`)

          : The package set selection for the configuration: a function
            that receives the package sets available where it is
            declared, by package config name, each for the system the
            configuration is evaluated for, and returns the set to run
            on. When null, the selection of the nearest configuration
            above applies, and the package set named `default` where
            none above selects.

          `moduleImports` (Null | (Lib -> [Module]); default `null`)

          : The selection from `lib.caisson.modules.nixidy`, as a
            function of the library that the configuration is evaluated
            with. It replaces the default selection, which is every
            entry named `default` followed by what the configurations
            above add.

          `extraModuleImports` (Null | (Lib -> [Module]); default `null`)

          : Modules added to the selection, whichever it is.

          `excludedDefaultModuleImports` (Null | (Lib -> [Module]); default `null`)

          : Registered modules removed from the default selection,
            matched by registry key, such as
            `lib: [ lib.caisson.modules.nixidy.<name> ]`. A module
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
              ecosystemSrc? :: Null | (AttrSet -> AttrSet);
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
            # (`lib.caisson.configs.nixidy.<name>`). A configuration
            # with nothing registered under its name is refused. A
            # top configuration whose `mkLib` call passes no `name` is not
            # refused when nothing is registered for the integration,
            # and has no config module. Pass `configModule = { };` for
            # none. Further
            # modules of the class are selected with `moduleImports`,
            # from the registry.
            configModule ? null,
            # The nixidy flake: a function of the dependencies passed
            # to mkLib that returns it, `dependencies:
            # dependencies.nixidy`. When absent, resolved from the
            # composition's declarations.
            ecosystemSrc ? null,
            # The package set the configuration runs on: a function
            # that receives the package sets available where it is
            # declared, by package config name, each for the system the
            # configuration is evaluated for, and returns the set to run on. When
            # absent, the selection of the nearest configuration above,
            # and the set named `default` where none above selects.
            defaultPkgs ? null,
            # The selection over the nixidy class of the registry. It
            # replaces the default of the class, which is every entry
            # named `default` followed by what the configurations
            # above added.
            moduleImports ? null,
            # A selection added to that selection, whichever it is.
            extraModuleImports ? null,
            # Registered modules removed from the default selection of
            # the nixidy class, matched by registry key: a function of
            # the configuration's lib,
            # `lib: [ lib.caisson.modules.nixidy.<name> ]`. Naming a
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
          [`mkConfiguration`](lib.md#lib.caisson.nixidy.mkConfiguration)
          with `ecosystemArgs`, which is merged over the `mkEnv`
          arguments last. Its `extraSpecialArgs`, the special
          arguments that nixidy hands the modules, join the special
          argument that caisson supplies, `_class`. They may not name
          `_class`, `lib`, or `pkgs`. nixidy gives the modules `lib`,
          its library with the composed library's namespaces added, and
          `pkgs`, the package set of the `mkEnv` call, which
          `ecosystemArgs.pkgs` replaces.

          # Inputs

          Takes an attribute set with the attributes of
          `mkConfiguration`, and `ecosystemArgs`:

          `configModule` (Null | Module; default `null`)

          : As for `mkConfiguration`.

          `ecosystemSrc` (Null | (AttrSet -> AttrSet); default `null`)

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

          : The `mkEnv` arguments, merged over the call that caisson
            composes.

          # Type

          ```
          mkConfigurationWithEcosystemArgs ::
            {
              configModule? :: Null | Module;
              ecosystemSrc? :: Null | (AttrSet -> AttrSet);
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
        nixidy =
          let
            prevNs = (prev.caisson or { }).nixidy or { };
          in
          prevNs
          // integration.namespace
          // {
            types = (prevNs.types or { }) // integration.namespace.types;
          };
      };
    };

}
