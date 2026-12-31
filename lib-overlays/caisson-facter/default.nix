# SPDX-License-Identifier: MIT
#
# The caisson-facter integration, the native facter integration: it
# owns the `caisson-facter` class. A facter configuration is the
# hardware of a machine: a module of that class with `facter.report`,
# the hardware report nixos-facter writes, as data. The values in the
# file `facter.reportPath` names are defaults of `facter.report`, each
# at its attribute path, so a module corrects one value of the report
# by defining it. It declares the NixOS configurations that run on
# that hardware the way any configuration declares NixOS
# configurations, under `caisson.children.nixos`, and the disk
# layouts on it under `caisson.children.caisson-disko`.
#
# The evaluation is an `evalModules` call of caisson over the report
# options, the assertions, the framework modules, the selection and the
# configuration's module, on the composed library. A project extends
# the class with further options about the hardware, beside the
# report. The outputs are the report, checked against the report
# versions the integration knows, the report as the file nixos-facter
# writes, the configuration as data and its hash. Every output fails
# with the messages of the assertions that do not hold.
#
# The default module of the class adds caisson's `caisson-facter-hardware`
# NixOS module to the nearest NixOS configurations nested in the facter
# configuration.
# That module hands the report to nixpkgs' `hardware.facter` module,
# which turns it into the NixOS settings of the hardware: kernel
# modules, firmware, microcode, graphics, networking. It adds caisson's
# `caisson-facter-hardware` caisson-disko module to the nearest disk
# layouts nested in the facter configuration, which gives a layout the report as its
# `facter.report`.
#
# A facter configuration is published under no output attribute set:
# no tool reads a facter configuration from a flake. Its outputs are on
# its manifest.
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
      context = "lib.caisson.caisson-facter";

      # The versions of the report nixos-facter writes that the
      # integration knows. A report of another version is refused, so
      # an unknown report is not handed to nixpkgs' `hardware.facter`.
      supportedReportVersions = [ 1 ];

      # The report options of the class: the report as data, and the
      # file nixos-facter writes. Each value in the file is a default
      # of the report at the same attribute path, at the priority of an
      # option default. A module that defines
      # `facter.report.uefi.supported` replaces that value and keeps
      # the rest of the file. A definition of a list replaces the list
      # in the file whole.
      reportOptions =
        { config, lib, ... }:
        {
          options.facter = {
            reportPath = lib.mkOption {
              type = lib.types.nullOr lib.types.path;
              default = null;
              description = ''
                The hardware report nixos-facter writes, `facter.json`. Each
                value in it is a default of `facter.report`, under the same
                attribute path, so a definition of one attribute of
                `facter.report` replaces that value and keeps the others. A
                list is replaced whole.
              '';
            };
            report = lib.mkOption {
              type = lib.types.attrsOf lib.types.anything;
              default = { };
              defaultText = lib.literalMD "the values in `facter.reportPath`, each a default, or `{ }`";
              description = ''
                The hardware report nixos-facter writes, as data: the values
                in `facter.reportPath`, with what the modules of the
                configuration define over them.
              '';
            };
          };
          config.facter.report = lib.mkIf (config.facter.reportPath != null) (
            lib.mapAttrsRecursive (_path: lib.mkOptionDefault) (
              builtins.fromJSON (builtins.readFile config.facter.reportPath)
            )
          );
        };

      # The assertions of the class: a module of the class adds one to
      # refuse the hardware, with a message saying why.
      assertionsOptions =
        { lib, ... }:
        {
          options.assertions = lib.mkOption {
            type = lib.types.listOf (
              lib.types.submodule {
                options = {
                  assertion = lib.mkOption {
                    type = lib.types.bool;
                    description = "Whether the hardware is accepted.";
                  };
                  message = lib.mkOption {
                    type = lib.types.str;
                    description = "Why the hardware is refused, when `assertion` is false.";
                  };
                };
              }
            );
            default = [ ];
            description = ''
              Conditions the hardware must meet. Every output of the facter
              configuration fails with the message of each assertion that is
              false.
            '';
          };
        };

      # A value as data: attributes whose names begin with `_`, and
      # functions, left out.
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

      # The outputs of an evaluated facter configuration, from its
      # `config`.
      hardwareOf =
        config:
        let
          inherit (config.facter) report;
          failed =
            builtins.map (assertion: assertion.message) (
              builtins.filter (assertion: !assertion.assertion) config.assertions
            )
            ++ (
              if report == { } || builtins.elem (report.version or null) supportedReportVersions then
                [ ]
              else
                [
                  "the facter report has version ${
                    builtins.toJSON (report.version or null)
                  }, and the versions caisson knows are ${builtins.toJSON supportedReportVersions}"
                ]
            );
          checked =
            value:
            if failed == [ ] then
              value
            else
              throw ''
                ${context}: the hardware is refused:
                ${builtins.concatStringsSep "\n" (builtins.map (message: "- ${message}") failed)}
              '';
          serializableConfig = checked (stripInternal (builtins.removeAttrs config [ "caisson" ]));
        in
        {
          report = checked report;
          # The report as the file nixos-facter writes.
          reportFile = builtins.toFile "facter.json" (builtins.toJSON (checked report));
          # The configuration as data: the report and what the modules of
          # the class declare about the hardware, without caisson's
          # options.
          inherit serializableConfig;
          # The identity of the hardware: the hash of the configuration
          # as data.
          hash = builtins.hashString "sha256" (builtins.toJSON serializableConfig);
        };

      # The evaluator's call, on the lib the configuration is evaluated with.
      # `ecosystemArgs`, which only the pattern of the `WithEcosystemArgs`
      # variant admits, is merged over the call last.
      evaluate =
        args:
        { lib, manifest }:
        let
          selection = lib.caisson.integrations;
          registry = lib.caisson.modules.caisson-facter or { };
          frameworkModules = selection.frameworkModules "caisson-facter" registry;
          moduleImports = selection.moduleImportsOf "caisson-facter" { inherit lib manifest; } args;

          # The configuration's module: the module passed, else the
          # configuration registered under the configuration's name
          # (`configs/caisson-facter/<name>`).
          name = manifest.name or null;
          configModule = selection.configModuleOf {
            inherit lib name;
            integration = "caisson-facter";
            configModule = args.configModule or null;
          };

          moduleList = [
            (selection.caissonModule {
              key = "caisson.caisson-facter.reportOptions";
              file = "caisson-caisson-facter:reportOptions";
              module = reportOptions;
            })
            (selection.caissonModule {
              key = "caisson.caisson-facter.assertionsOptions";
              file = "caisson-caisson-facter:assertionsOptions";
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
            context = "lib.caisson.caisson-facter.mkConfigurationWithEcosystemArgs";
          } { inherit lib; } args;
          evaluation = lib.evalModules (
            {
              class = "caisson-facter";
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
          # What evalModules received: the report options and the
          # assertions, the framework module of the class, the modules
          # selected from the registry and the configuration's
          # module. The report is data, read from `facter.reportPath`.
          modules = moduleList;
          outputs = hardwareOf evaluated.config;
        };

      configuration =
        args:
        final.caisson.integrations.mkModuleConfiguration {
          selection = {
            class = "caisson-facter";
            inherit args;
          };
          type = "caisson-facter";
          defaultPkgs = args.defaultPkgs or null;
          evaluate = evaluate args;
        };

      integration = final.caisson.integrations.mkIntegration {
        name = "caisson-facter";
        class = "caisson-facter";
        /**
          Builds a caisson-facter configuration: a hardware report
          with the NixOS configurations that run on that hardware
          nested under `caisson.children.nixos`.

          The result is a configuration, called with `{ name, parent }`.
          The configuration that declares it under
          `caisson.children.caisson-facter.<name>` finalizes it. The
          integration resolves no ecosystem source.

          # Inputs

          Takes an attribute set with these attributes:

          `configModule` (Null | Module; default `null`)

          : The facter configuration's module: `facter.report` or
            `facter.reportPath`, and the NixOS configurations that run
            on the hardware under `caisson.children.nixos`. When null,
            the configuration registered under its name in
            `configs/caisson-facter`. A configuration with nothing
            registered under its name is refused. A caisson top whose
            `mkLib` call passes no `name` is not refused when nothing is
            registered for the integration, and has no config module.
            Pass `configModule = { };` for none.

          `defaultPkgs` (Null | (AttrSet -> AttrSet); default `null`)

          : The package set selection for the configurations nested in
            it: a function that receives the package sets available to
            each, by package config name, and returns the set to run
            on.

          `moduleImports` (Null | (Lib -> [Module]); default `null`)

          : The selection from the `caisson-facter` class of
            `lib.caisson.modules`, as a function of the library that
            the configuration is evaluated with. It replaces the
            default selection, which is every entry named `default`
            followed by what the configurations above add.

          `extraModuleImports` (Null | (Lib -> [Module]); default `null`)

          : Modules added to the selection, whichever it is.

          `excludedDefaultModuleImports` (Null | (Lib -> [Module]); default `null`)

          : Registered modules removed from the default selection,
            matched by registry key, such as
            `lib: [ lib.caisson.modules.caisson-facter.<name> ]`. A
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
            # The facter configuration's module: `facter.report` or
            # `facter.reportPath`, and the NixOS configurations that run
            # on the hardware under `caisson.children.nixos`. When
            # absent, the configuration registered under the
            # configuration's name (`lib.caisson.configs.caisson-facter.<name>`).
            # A configuration with nothing registered under its name is
            # refused. A caisson top whose `mkLib` call passes no `name`
            # is not refused when nothing is registered for the
            # integration, and has no config module. Pass
            # `configModule = { };` for none. Further
            # modules of the class are selected with
            # `moduleImports`, from the registry.
            configModule ? null,
            # The package set the child configurations of this
            # configuration run on: a function that receives the package sets available
            # to each, by package config name, and returns the set to
            # run on.
            defaultPkgs ? null,
            # The selection over the caisson-facter class of the
            # registry. It replaces the default of the class, which is
            # every entry named `default` followed by what the
            # configurations above added.
            moduleImports ? null,
            # A selection added to that selection, whichever it is.
            extraModuleImports ? null,
            # Registered modules removed from the default selection of
            # the caisson-facter class, matched by registry key: a
            # function of the configuration's lib,
            # `lib: [ lib.caisson.modules.caisson-facter.<name> ]`.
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
          }@args:
          configuration args;
        /**
          [`mkConfiguration`](lib.md#lib.caisson.caisson-facter.mkConfiguration)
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

          : The arguments of the `evalModules` call, merged over the
            call that caisson composes.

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
        extra = {
          # The versions of the report nixos-facter writes that the
          # integration accepts.
          inherit supportedReportVersions;
        };
      };
    in
    {
      caisson = (prev.caisson or { }) // {
        caisson-facter =
          let
            prevNs = (prev.caisson or { }).caisson-facter or { };
          in
          prevNs
          // integration.namespace
          // {
            types = (prevNs.types or { }) // integration.namespace.types;
          };
      };
    };

}
