# SPDX-License-Identifier: MIT
#
# The caisson-nixops4-resource integration: a NixOps4 resource,
# a component that represents one real-world entity, which a provider
# creates, updates and destroys.
# A resource is a member of a caisson-nixops4-composite configuration,
# nested in the composite, and a deferred configuration like the composite
# (caisson-core's `mkDeferredConfiguration`). Its args are
# `outputValues`, its outputs as NixOps4 passes them, and
# `resourceProviderSystem`, the system NixOps4 runs providers on. The
# composite finalizes it with its part of the composite's args.
#
# A resource is evaluated with the resource options of NixOps4
# (`nix/component/resource.nix`), its `type` option and its
# `providers` option. `type` is a resource type of a provider, which
# the composite usually writes from its `providers`. The resource
# gets its outputs as `config.outputs`. It gets the outputs of
# the other members of its composite through what the composite writes
# into it, from the composite's `members` module argument. It holds no
# NixOps4 members: `members` is not an option here, and setting it is
# refused where it is set.
#
# Caisson configurations may be nested in a resource, such as a
# NixOS configuration with its home-manager configurations. NixOps4
# does not evaluate them. A module of the class turns them into the
# resource's inputs: the NixOS adapter, registered as `nixos` in the
# class and selected by its default module, deploys the NixOS
# configuration that belongs to a resource. That NixOS configuration
# is a child of the resource, or is nested in a structural group or a
# disk layout that the resource declares.
#
# The resource declares which of its outputs a tool that evaluates the
# components ahead of time may keep in a cache (`cacheableOutputs`);
# NixOps4 marks no output as secret, so none is cacheable unless
# listed.
#
# The helpers the composite integration, the upstream-compatible
# integration and the NixOS adapters build on are published under
# `extra`, as `lib.caisson.caisson-nixops4-resource.<helper>`.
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
      resourceType = "caisson-nixops4-resource";
      context = "caisson.${resourceType}";

      # A configuration's NixOps4 ecosystem, whose refusals name its
      # manifest's integration: this integration, or the composite and
      # nixops4 integrations, which take NixOps4 through it.
      ecosystemOf = manifest: ecosystem // { context = "caisson.${manifest.type or resourceType}"; };
      resolveEcosystemSrc =
        args: final.caisson.integrations.resolveEcosystemSrc (ecosystemOf args.manifest) args;
      ecosystemAccountOf =
        args: final.caisson.integrations.ecosystemAccountOf (ecosystemOf args.manifest) args;
      ecosystem = {
        name = "nixops4";
        inherit context;
        # NixOps4's component modules are files of its source, which the
        # composite and resource integrations evaluate in caisson's
        # evaluations; its `local` provider is a module its flake
        # publishes.
        holds = [
          "nix/component/base-modules.nix"
          "nix/component/resource.nix"
          "nix/component/provider-values.nix"
          "nix/component/provider-declarations.nix"
        ];
        publishes = [
          [
            "modules"
            "nixops4Provider"
          ]
        ];
      };

      /**
        The NixOps4 source of a configuration, checked to hold the
        NixOps4 component modules.

        The source is `explicit` when it is given. Otherwise it is what
        the composition declares or pins under the name `nixops4`, as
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
        resolveEcosystemSrc {
          inherit explicit manifest;
        };

      /**
        A NixOps4 component module: the file
        `nix/component/<name>.nix` in the NixOps4 source. A resource
        evaluates the components `resource`, `provider-values`, and
        `provider-declarations`.

        # Inputs

        `src`

        : The NixOps4 source.

        `name`

        : The file name of the component, less `.nix`.

        # Type

        ```
        componentModule :: AttrSet -> String -> String
        ```

        # Examples

        ```nix
        componentModule src "resource"
        => "${src}/nix/component/resource.nix"
        ```
      */
      componentModule = src: name: "${src}/nix/component/${name}.nix";

      /**
        The package set for a deploying system: the set that the
        package set selection for the configuration that `manifest`
        describes returns, for that system.

        # Inputs

        `manifest`

        : The configuration's manifest.

        `system`

        : The deploying system, such as `"x86_64-linux"`.

        # Type

        ```
        pkgsFor :: AttrSet -> String -> AttrSet
        ```
      */
      pkgsFor =
        manifest: system:
        let
          what = "the deployment for ${system}";
          pkgSets = final.caisson.integrations.pkgSetsForSystem { inherit context what; } manifest system;
        in
        final.caisson.integrations.pkgSetOf { inherit context what; } manifest pkgSets;

      /**
        A member path, as NixOps4 writes it in its messages: the names
        joined with `.`, or "the root" for the empty path.

        # Inputs

        `path`

        : The member path, a list of names.

        # Type

        ```
        showPath :: [String] -> String
        ```

        # Examples

        ```nix
        showPath [ "web" "db" ]
        => "web.db"
        ```
      */
      showPath = path: if path == [ ] then "the root" else builtins.concatStringsSep "." path;

      # The integrations whose configurations are composites: the
      # native composite and the root of the upstream-compatible
      # integration.
      compositeTypes = [
        "caisson-nixops4-composite"
        "nixops4"
      ];

      /**
        The member path of a component from the root, as the NixOps4
        option `absoluteMemberPath` holds it.

        The path is empty for a component whose parent is not a
        composite, which is the root. Otherwise it is the path of the
        parent, taken from the childless manifest of the composite,
        followed by the name of the component. It is built from the
        attribute names that the components are declared under, such
        as `nas-1` for
        `caisson.children.caisson-nixops4-resource.nas-1`.

        # Inputs

        `manifest`

        : The manifest of the component.

        # Type

        ```
        absoluteMemberPathOf :: AttrSet -> [String]
        ```
      */
      absoluteMemberPathOf =
        manifest:
        if builtins.elem (manifest.parent.type or null) compositeTypes then
          manifest.parent.outputs.path ++ [ manifest.name ]
        else
          [ ];

      /**
        The NixOS configuration that a resource deploys: the only NixOS
        configuration nested in the resource, evaluated for one system.

        A resource that declares no NixOS configuration, or more than
        one, is refused, and so is a NixOS configuration evaluated for
        more than one system. The message for a resource with more than
        one NixOS configuration names each of them.

        # Inputs

        Takes an attribute set with these attributes:

        `context` (String; _required_)

        : The module that calls the function, which the messages name.

        `resource` (String; _required_)

        : The name of the resource.

        `declared` (AttrSet; _required_)

        : The NixOS configurations nested in the resource, by name.

        # Type

        ```
        nixosConfigurationOf ::
          {
            context :: String;
            resource :: String;
            declared :: AttrSet;
          }
          -> AttrSet
        ```
      */
      nixosConfigurationOf =
        {
          context,
          resource,
          declared,
        }:
        let
          names = builtins.attrNames declared;
          only = declared.${builtins.head names};
          results = builtins.attrValues only;
        in
        if names == [ ] then
          throw ''
            ${context}: the resource `${resource}` declares no NixOS configuration, and a resource that
            deploys NixOS declares one, as `caisson.children.nixos.<name>`.
          ''
        else if builtins.length names != 1 then
          throw ''
            ${context}: the resource `${resource}` declares the NixOS configurations
            ${
              builtins.concatStringsSep ", " (builtins.map (n: "`${n}`") names)
            }, and a resource deploys a single NixOS configuration.
            Declare each as the NixOS configuration of a separate resource.
          ''
        else if (only._type or null) == "caisson-manifest" then
          only
        else if builtins.length results == 1 then
          builtins.head results
        else
          throw ''
            ${context}: the NixOS configuration `${builtins.head names}` of the resource
            `${resource}` is evaluated for ${builtins.concatStringsSep ", " (builtins.attrNames only)},
            and a resource deploys a single evaluation result. Nest it in a configuration that evaluates its children for a single system.
          '';

      /**
        The discovery program of a root composite, which prints the
        args that NixOps4 recorded.

        The program runs `nixops4 state dump` for each state resource,
        in the working directory, which NixOps4 finds the flake from.
        It passes the arguments it is run with on to NixOps4, such as
        `--override-input`. It prints
        `{ outputValues, resourceProviderSystem }`, with `system` as
        `resourceProviderSystem`. Only tracked resources have recorded
        outputs. NixOps4 refuses to dump a state resource that does not
        exist yet, so the program fails until an apply creates every
        state resource. It is built with the package set that the
        selection for the root picks for `system`.

        # Inputs

        Takes an attribute set with these attributes:

        `manifest` (AttrSet; _required_)

        : The manifest of the root composite.

        `src` (AttrSet; _required_)

        : The NixOps4 source, which provides the `nixops4` package.

        `stateResources` ([String]; _required_)

        : The member paths of the state resources, each joined with
          `.`.

        `system` (String; _required_)

        : The system of the tool that runs the program.

        # Type

        ```
        discoverArgsOf ::
          {
            manifest :: AttrSet;
            src :: AttrSet;
            stateResources :: [String];
            system :: String;
          }
          -> Derivation
        ```
      */
      discoverArgsOf =
        {
          manifest,
          src,
          stateResources,
          system,
        }:
        let
          pkgs = pkgsFor manifest system;
        in
        pkgs.writeShellApplication {
          name = "caisson-nixops4-discover";
          runtimeInputs = [
            src.packages.${system}.nixops4
            pkgs.jq
          ];
          text = ''
            merged='{}'
            states=(${final.escapeShellArgs stateResources})
            for state in "''${states[@]}"; do
              dump=$(nixops4 "$@" state dump "$state")
              merged=$(jq -cn --argjson merged "$merged" --argjson dump "$dump" '
                def outputValues:
                  ((.resources // {}) | map_values(.output_properties))
                  + ((.composites // {}) | map_values(outputValues));
                $merged * ($dump | outputValues)
              ')
            done
            jq -cn --argjson merged "$merged" '{ outputValues: $merged, resourceProviderSystem: "${system}" }'
          '';
        };

      # The arg `resourceProviderSystem`, which every component takes.
      # A system name is no secret, so it is cacheable.
      systemArg = final.caisson-core.mkArg {
        cacheable = true;
        type = "string";
        description = "The system NixOps4 runs providers and the programs of resources on.";
      };

      /**
        The module that declares the options of the
        `caisson-nixops4-resource` class beside the options that
        NixOps4 declares.

        It declares `cacheableOutputs`, the names of the outputs of the
        resource that a tool which evaluates the components ahead of
        time may keep in a cache that only its user can read. NixOps4
        marks no output as secret, so an output is not cacheable unless
        the list names it. It defaults to `[ ]`.

        # Type

        ```
        resourceOptions :: Module
        ```
      */
      resourceOptions =
        { lib, ... }:
        {
          options.cacheableOutputs = lib.mkOption {
            type = lib.types.listOf lib.types.str;
            default = [ ];
            description = ''
              The names of the outputs of this resource that a tool which
              evaluates the components ahead of time may keep in a cache
              only its user can read. NixOps4 marks no output as secret,
              so an output is not cacheable unless it is listed here.
            '';
          };
        };

      # The module that declares `ecosystemSrc`, the NixOps4 source
      # `src` that the resource resolved, for the resource modules that
      # use the source, such as the NixOS adapter.
      ecosystemSrcModule =
        src:
        { lib, ... }:
        {
          options.ecosystemSrc = lib.mkOption {
            type = lib.types.raw;
            readOnly = true;
            internal = true;
            description = ''
              The resource's NixOps4 source: the source its
              `ecosystemSrc` selects, else the source the composition
              declares or pins under the name `nixops4`.
            '';
          };
          config.ecosystemSrc = src;
        };

      /**
        Builds a NixOps4 resource of another module class. The
        `nixops4` integration builds its resources with it, with its
        class and its modules.

        The resource is evaluated with the modules that `baseModules`
        returns. The native integration evaluates its class with the
        NixOps4 `resource`, `provider-values`, and
        `provider-declarations` components.

        # Inputs

        The first argument is an attribute set with these attributes:

        `class` (String; _required_)

        : The module class of the resource.

        `type` (String; default `"caisson-nixops4-resource"`)

        : The integration that the configuration manifest records as
          `type`.

        `context` (String; default `"caisson.caisson-nixops4-resource"`)

        : The integration, as `caisson.<namespace>`, that opens a
          refusal of the special arguments.

        `baseModules` (AttrSet -> [Module]; _required_)

        : The modules the resource is evaluated with before the
          framework modules. It receives the NixOps4 source and the
          member path.

        The second argument takes the arguments of
        [`mkConfiguration`](lib.md#lib.caisson.caisson-nixops4-resource.mkConfiguration),
        and `ecosystemArgs`.

        # Type

        ```
        mkResourceConfiguration ::
          {
            class :: String;
            type? :: String;
            context? :: String;
            baseModules :: AttrSet -> [Module];
          }
          -> AttrSet
          -> DeferredConfiguration
        ```
      */
      mkResourceConfiguration =
        {
          class,
          type ? resourceType,
          context ? "caisson.caisson-nixops4-resource",
          baseModules,
        }:
        settings:
        let
          # The evaluator's call with the args `args`, on the lib the
          # configuration is evaluated with: the base modules, the outputs and the
          # member path, the framework modules of the class, the
          # selection and the configuration's module, with the composed
          # library as the `lib` special argument and the deploying
          # system as `resourceProviderSystem`, as NixOps4 passes it.
          # `ecosystemArgs` is merged over the call last.
          evaluate =
            args:
            { lib, manifest }:
            let
              selection = lib.caisson.integrations;
              path = absoluteMemberPathOf manifest;
              src = ecosystemSrcOf {
                explicit = settings.ecosystemSrc or null;
                inherit manifest;
              };
              registry = lib.caisson.modules.${class} or { };
              frameworkModules = selection.frameworkModules class registry;
              moduleImports = selection.moduleImportsOf class { inherit lib manifest; } settings;
              name = manifest.name or null;
              configModule = selection.configModuleOf {
                inherit lib name;
                integration = type;
                configModule = settings.configModule or null;
              };
              # The modules of a module evaluation in which the
              # outputs of the resource are `outputs`, with what NixOps4 gives a
              # resource beside them, its member path.
              modulesWith =
                outputs:
                baseModules { inherit src path; }
                ++ [
                  (selection.caissonModule {
                    key = "caisson.${type}.outputs";
                    file = "caisson-${type}:outputs";
                    module = {
                      config.outputs = _: { config = outputs; };
                      config.absoluteMemberPath = path;
                    };
                  })
                ]
                ++ frameworkModules
                ++ moduleImports registry
                ++ (if configModule == null then [ ] else [ configModule ]);
              # The special arguments, and the module that refuses the
              # configuration where they name one caisson supplies.
              special =
                selection.ecosystemSpecialArgsOf
                  {
                    inherit context;
                  }
                  {
                    inherit lib;
                    inherit (args) resourceProviderSystem;
                  }
                  settings;
              evaluationOf =
                modules:
                lib.evalModules (
                  {
                    inherit class;
                    modules = modules ++ special.modules;
                    specialArgs = special.value;
                  }
                  // selection.ecosystemArgsBeside { } settings
                );
              # The outputs are the output values NixOps4 passes. An
              # output NixOps4 has not passed fails when it is forced,
              # naming itself.
              moduleList = modulesWith args.outputValues;
              deferred = final.caisson.integrations.deferOptionCheck manifest (evaluationOf moduleList);
              evaluated = deferred.value;
              # The evaluation result that names the outputs, for `argsNeeded`.
              # Reading an output fails there with an error that names
              # the resource, since NixOps4 needs the names of the
              # outputs before it has their values.
              naming = evaluationOf (
                modulesWith (throw ''
                  caisson.${resourceType}: the resource at ${showPath path} uses its outputs in its
                  `outputsSkeleton`, which names its outputs. NixOps4 needs the names of the
                  outputs of a resource before it has their values.
                '')
              );
              cacheableOutputs = evaluated.config.cacheableOutputs or [ ];
            in
            {
              inherit (deferred)
                value
                config
                options
                graph
                confirm
                ;
              ecosystems.nixops4 = ecosystemAccountOf {
                explicit = settings.ecosystemSrc or null;
                inherit manifest;
              };
              # NixOps4's component modules are recorded as modules of
              # the NixOps4 source.
              modules = final.caisson.integrations.inEcosystem {
                name = "nixops4";
                inherit src;
              } moduleList;
              outputs = {
                inherit path cacheableOutputs;
                # What NixOps4 evaluates of the resource.
                export.resource = evaluated.config._resourceForNixOps;
                providerConfigs = evaluated.config.providers;
              };
              # The deploying system and the outputs of the resource,
              # which its type names. An output is cacheable when the
              # resource lists it.
              argsNeeded = {
                resourceProviderSystem = systemArg;
                outputValues = builtins.mapAttrs (
                  output: _:
                  final.caisson-core.mkArg {
                    cacheable = builtins.elem output cacheableOutputs;
                    description = "An output of the resource at ${showPath path}.";
                  }
                ) naming.config.outputsSkeleton;
              };
            };
        in
        final.caisson-core.mkDeferredConfiguration {
          inherit type class;
          configuration =
            {
              name,
              parent,
              args,
            }:
            final.caisson.integrations.mkModuleConfiguration {
              selection = {
                inherit class;
                args = settings;
              };
              inherit type;
              defaultPkgs = settings.defaultPkgs or null;
              evaluate = evaluate args;
            } { inherit name parent; };
        };

      configuration = mkResourceConfiguration {
        class = resourceType;
        baseModules =
          { src, ... }:
          [
            (componentModule src "resource")
            (componentModule src "provider-values")
            (componentModule src "provider-declarations")
            (final.caisson.integrations.caissonModule {
              key = "caisson.${resourceType}.resourceOptions";
              file = "caisson-${resourceType}:resourceOptions";
              module = resourceOptions;
            })
            (final.caisson.integrations.caissonModule {
              key = "caisson.${resourceType}.ecosystemSrc";
              file = "caisson-${resourceType}:ecosystemSrc";
              module = ecosystemSrcModule src;
            })
          ];
      };

      integration = final.caisson.integrations.mkIntegration {
        name = resourceType;
        class = resourceType;
        /**
          Builds a NixOps4 resource in caisson's form, as a deferred
          configuration (see
          [Deferred configurations](lib.md#deferred-configurations)).

          The composite that declares it under
          `caisson.children.caisson-nixops4-resource.<name>` finalizes
          it with its part of the args that the composite was given.

          # Inputs

          Takes an attribute set with these attributes:

          `configModule` (Null | Module; default `null`)

          : The resource's module: its `type`, `inputs`, the options of
            the modules it selects, and the caisson configurations
            nested in the resource. When null, the configuration
            registered under its name in
            `configs/caisson-nixops4-resource`. A configuration with
            nothing registered under its name is refused. A top configuration
            whose `mkLib` call passes no `name` is not refused when
            nothing is registered for the integration, and has no config
            module. Pass `configModule = { };` for none.

          `defaultPkgs` (Null | (AttrSet -> AttrSet); default `null`)

          : The package set selection for the configurations nested in
            the resource: a function that receives the package sets
            available, by package config name, and returns the set to
            run on.

          `ecosystemSrc` (Null | (AttrSet -> AttrSet); default `null`)

          : The NixOps4 flake, as a function of the dependencies passed
            to `mkLib`, such as `dependencies: dependencies.nixops4`.
            When null, it is resolved from the composition under the
            name `nixops4`.

          `moduleImports` (Null | (Lib -> [Module]); default `null`)

          : The selection from the `caisson-nixops4-resource` class of
            `lib.caisson.modules`, as a function of the library that
            the configuration is evaluated with. It replaces the
            default selection.

          `extraModuleImports` (Null | (Lib -> [Module]); default `null`)

          : Modules added to the selection, whichever it is.

          `excludedDefaultModuleImports` (Null | (Lib -> [Module]); default `null`)

          : Registered modules removed from the default selection,
            matched by registry key. A module that the default does not
            hold is not an error. It removes no module beside
            `moduleImports`.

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
              ecosystemSrc? :: Null | (AttrSet -> AttrSet);
              moduleImports? :: Null | (Lib -> [Module]);
              extraModuleImports? :: Null | (Lib -> [Module]);
              excludedDefaultModuleImports? :: Null | (Lib -> [Module]);
              tags? :: Null | [String];
              extraTags? :: Null | [String];
              excludedDefaultTags? :: Null | [String];
            }
            -> DeferredConfiguration
          ```
        */
        mkConfiguration =
          {
            # The resource's module: its `type`, `inputs`, the options
            # of the modules it selects, and the caisson configurations
            # nested in the resource. When absent, the configuration
            # registered under the configuration's name. A
            # configuration with nothing registered under its name is
            # refused. A top configuration whose `mkLib` call passes no `name`
            # is not refused when nothing is registered for the
            # integration, and has no config module. Pass
            # `configModule = { };` for none.
            configModule ? null,
            # The package set the child configurations run on: a
            # function that receives the package sets available, by
            # package config name, and returns the set to run on.
            defaultPkgs ? null,
            # The NixOps4 flake: a function of the dependencies passed
            # to mkLib that returns it, `dependencies:
            # dependencies.nixops4`. When absent, resolved from the
            # composition's declarations.
            ecosystemSrc ? null,
            # The selection over the caisson-nixops4-resource class of
            # the registry, replacing the default of the class.
            moduleImports ? null,
            # A selection added to that selection, whichever it is.
            extraModuleImports ? null,
            # Registered modules removed from the default selection of
            # the caisson-nixops4-resource class, matched by registry
            # key: a function of the configuration's lib,
            # `lib: [ lib.caisson.modules.caisson-nixops4-resource.<name> ]`.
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
          }@settings:
          configuration settings;
        /**
          [`mkConfiguration`](lib.md#lib.caisson.caisson-nixops4-resource.mkConfiguration)
          with `ecosystemArgs`, which is merged last over the
          `evalModules` call for the resource. Its `specialArgs` join
          the special arguments that caisson supplies, `lib` and
          `resourceProviderSystem`, which it may not name.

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
              ecosystemArgs? :: Null | AttrSet;
            }
            -> DeferredConfiguration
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
            ecosystemArgs ? null,
          }@settings:
          configuration settings;
        # What the composite integration, the upstream-compatible
        # integration and the NixOS adapters build on.
        extra = {
          inherit
            mkResourceConfiguration
            resourceOptions
            ecosystemSrcOf
            componentModule
            pkgsFor
            showPath
            absoluteMemberPathOf
            nixosConfigurationOf
            discoverArgsOf
            systemArg
            ;
          /**
            Where the NixOps4 source of a configuration came from, as a
            manifest records it under `ecosystems.nixops4`. It takes
            the arguments of
            [`ecosystemSrcOf`](lib.md#lib.caisson.caisson-nixops4-resource.ecosystemSrcOf).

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
          ecosystemAccountOf = { explicit, manifest }: ecosystemAccountOf { inherit explicit manifest; };
        };
      };
    in
    {
      caisson = (prev.caisson or { }) // {
        caisson-nixops4-resource =
          let
            prevNs = (prev.caisson or { }).caisson-nixops4-resource or { };
          in
          prevNs
          // integration.namespace
          // {
            types = (prevNs.types or { }) // integration.namespace.types;
          };
      };
    };

}
