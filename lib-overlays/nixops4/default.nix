# SPDX-License-Identifier: MIT
#
# The nixops4 integration, the upstream-compatible one: the module of a
# nixops4 configuration is a root module as NixOps4 users write root
# modules for NixOps4's `mkRoot`, of NixOps4's class `nixops4Component`,
# and caisson evaluates every component under the root. The native
# integrations, caisson-nixops4-composite and caisson-nixops4-resource,
# take caisson's form instead.
#
# A nixops4 configuration is the root, a composite and a
# deferred configuration as a native composite is. Its modules are its
# `configModule`, or the configuration registered under its name
# (`configs/nixops4/nixops4`), and the modules selected from the
# registry of the `nixops4Component` class, as for a configuration of
# any integration. Declared where no composite holds it, it is
# published as the native root is. Every component is
# evaluated with NixOps4's class name, so a module that sets
# `_class = "nixops4Component"` loads, and with NixOps4's resource, type
# and providers options.
#
# Upstream declares `members` and the resource options on every
# component and decides which kind a component is when its export is
# read: a component whose `resourceType` is defined is a resource. A
# composite here declares `members` again, as `lazyAttrsOf
# deferredModule`, and decides the same way for each member, with a
# probe evaluation of the member's modules over the base modules of
# NixOps4. A member becomes a caisson-nixops4-resource or a
# caisson-nixops4-composite configuration nested in the
# composite, evaluated with the same modules. A member that sets `type`
# and also has members is refused; upstream drops the members. A root
# that sets `type` is refused where its members are read, as NixOps4
# refuses a root that is a resource.
#
# The `members` module argument and `config.members` are what upstream
# gives: in a composite, the configs of its members, which a composite
# reads to wire one member to another (`members.db.outputs.address`)
# and to name the state resource another member is tracked in
# (`state = members.state`); in a resource, nothing. A composite reads
# its members' configs through its full evaluation, so every composite
# sets `unsafeCrossChildReferences` for the class of its members.
#
# A member that imports nixops4-nixos's module gets its `nixos.module`
# evaluated as a caisson NixOS configuration nested in the
# member. The module `nixos` of the `nixops4Component` class does this
# in place of the `nixosSystem` call of nixops4-nixos.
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
    # The native integrations, whose evaluators this integration builds on.
    ((mkLibOverlay ../caisson-nixops4-composite) // { key = "caisson-nixops4-composite"; })
    ((mkLibOverlay ../caisson-nixops4-resource) // { key = "caisson-nixops4-resource"; })
  ];

  overlay =
    final: prev:
    let
      composites = final.caisson.caisson-nixops4-composite;
      resources = final.caisson.caisson-nixops4-resource;
      context = "caisson.nixops4";
      upstreamClass = "nixops4Component";
      compositeType = "caisson-nixops4-composite";
      resourceType = "caisson-nixops4-resource";

      # The options every upstream component has beside `members`:
      # NixOps4's resource, type and providers options.
      componentBase = src: [
        (resources.componentModule src "resource")
        (resources.componentModule src "provider-values")
        (resources.componentModule src "provider-declarations")
      ];

      # The modules of a component, as the configuration's module.
      modulesModule =
        modules:
        final.caisson.integrations.caissonModule {
          key = "caisson.nixops4.component";
          file = "caisson-nixops4:component";
          module = {
            imports = modules;
          };
        };

      # Which caisson integration the member `name` of the composite at
      # `path` becomes, by upstream's test: a resource when its
      # `resourceType` is defined, a composite otherwise. The probe
      # evaluates the member's modules over NixOps4's base modules,
      # with the special arguments the member receives, without the
      # check of definitions of options that do not exist
      # (`uncheckedModule`). The configuration the member becomes checks
      # them where it is read, so a misspelled option fails that member
      # alone.
      kindOf =
        {
          lib,
          src,
          specialArgs,
          path,
        }:
        name: module:
        let
          probe = lib.evalModules {
            class = upstreamClass;
            inherit specialArgs;
            modules = [
              "${src}/nix/component/base-modules.nix"
              module
              final.caisson.integrations.uncheckedModule
            ];
          };
          isResource = probe.options.resourceType.isDefined;
          hasMembers = builtins.attrNames probe.config.members != [ ];
        in
        if isResource && hasMembers then
          throw ''
            ${context}: the member ${resources.showPath (path ++ [ name ])} sets `type`, which makes it a
            resource, and declares members, which a resource does not hold.
            NixOps4 would drop them; declare them in a composite instead.
          ''
        else if isResource then
          resourceType
        else
          compositeType;

      # The module of an upstream composite at `path` that declares
      # `members` and turns the modules defined there into child
      # configurations of the composite. The members are computed
      # from the definitions of `members`, since its value is the
      # members' configs: in the full evaluation those of the members
      # the composite finalized (`finalized`), and in the childless
      # evaluation those in the result of the full evaluation
      # (`crossChildFull`), which caisson-core hands the evaluator of
      # the composite because the composite sets
      # `unsafeCrossChildReferences`. The root is a composite: a root
      # whose `resourceType` is defined is refused where its members are
      # read, as NixOps4 refuses a root that is a resource. A member is
      # a resource or a composite by `kindOf`.
      membersModule =
        ctx:
        {
          src,
          path,
          finalized,
          crossChildFull,
        }:
        final.caisson.integrations.caissonModule {
          key = "caisson.nixops4.memberComponents";
          file = "caisson-nixops4:memberComponents";
          module =
            {
              lib,
              options,
              resourceProviderSystem,
              ...
            }:
            let
              manifest = lib.caisson-core.evalManifest;
              declared = options.members.type.merge options.members.loc options.members.definitionsWithLocations;
              kinds = builtins.mapAttrs (kindOf {
                inherit lib src path;
                specialArgs = ctx.specialArgs // {
                  inherit lib resourceProviderSystem;
                };
              }) declared;
              ofKind =
                kind:
                if path == [ ] && options.resourceType.isDefined then
                  throw ''
                    ${context}: the root sets `type`, which makes it a resource. NixOps4 requires
                    the root to be a composite, which holds the members, so it can not also be
                    a resource. Declare the resource as a member, such as `members.myResource`.
                  ''
                else
                  lib.filterAttrs (name: _: kinds.${name} == kind) declared;
              members =
                if manifest.childless then
                  (crossChildFull.children.${compositeType} or { })
                  // (crossChildFull.children.${resourceType} or { })
                else
                  finalized;
            in
            {
              options.members = lib.mkOption {
                type = lib.types.lazyAttrsOf lib.types.deferredModule;
                default = { };
                apply = _: builtins.mapAttrs (_: member: member.value.config) members;
                description = ''
                  The member components, by name, as NixOps4 declares them: a
                  member that sets `type` is a resource, any other a composite.
                  Read back, each is the config of that member.
                '';
              };
              # A composite reads its members' configs, through its full
              # evaluation.
              config.caisson.forDirectChildren.unsafeCrossChildReferences.${upstreamClass} = true;
              config.caisson.children.${compositeType} = builtins.mapAttrs (
                _: module: compositeOf ctx [ module ]
              ) (ofKind compositeType);
              config.caisson.children.${resourceType} = builtins.mapAttrs (_: module: resourceOf ctx [ module ]) (
                ofKind resourceType
              );
            };
        };

      # The outputs of the resource at `path` that a tool may cache, from
      # the allow-list of the nixops4 configuration.
      cacheableModule =
        ctx: path:
        final.caisson.integrations.caissonModule {
          key = "caisson.nixops4.cacheableOutputs";
          file = "caisson-nixops4:cacheableOutputs";
          module =
            { lib, ... }:
            {
              options.cacheableOutputs = lib.mkOption {
                type = lib.types.listOf lib.types.str;
                default = ctx.cacheableOutputs.${builtins.concatStringsSep "." path} or [ ];
                readOnly = true;
                description = ''
                  The outputs of this resource a tool may cache, from
                  `cacheableOutputs` of the nixops4 configuration.
                '';
              };
            };
        };

      # A resource holds no members, so its `members` module argument is
      # empty, as it is upstream.
      resourceMembersModule = final.caisson.integrations.caissonModule {
        key = "caisson.nixops4.resourceMembers";
        file = "caisson-nixops4:resourceMembers";
        module = {
          _module.args.members = { };
        };
      };

      # The arguments the native constructors receive for a component
      # with `modules`.
      componentArgs =
        ctx: modules:
        {
          configModule = modulesModule modules;
          inherit (ctx) ecosystemSrc;
        }
        // (if ctx.specialArgs == { } then { } else { ecosystemArgs.specialArgs = ctx.specialArgs; });

      # An upstream composite of the integration `type`: NixOps4's class
      # and options, `members` declared and its definitions declared
      # as child configurations of the composite, and `config.members` as its `members`
      # argument. `settings` are further arguments of the native
      # constructor.
      compositeWith =
        {
          type ? compositeType,
          settings ? { },
        }:
        ctx: modules:
        composites.mkCompositeConfiguration {
          inherit type;
          context = "lib.caisson.nixops4.mkConfigurationWithEcosystemArgs";
          class = upstreamClass;
          baseModules =
            {
              src,
              path,
              finalized,
              crossChildFull,
            }:
            componentBase src
            ++ [
              (membersModule ctx {
                inherit
                  src
                  path
                  finalized
                  crossChildFull
                  ;
              })
            ];
          membersArg = { config, ... }: config.members;
        } (componentArgs ctx modules // settings);

      compositeOf = compositeWith { };

      # An upstream resource: NixOps4's class and options, and the
      # outputs the configuration allows a tool to cache.
      resourceOf =
        ctx: modules:
        resources.mkResourceConfiguration {
          context = "lib.caisson.nixops4.mkConfigurationWithEcosystemArgs";
          class = upstreamClass;
          baseModules =
            { src, path }:
            componentBase src
            ++ [
              (cacheableModule ctx path)
              resourceMembersModule
            ];
        } (componentArgs ctx modules);

      # The root composite of the integration `nixops4`, with the
      # configuration's module, the allow-list, the package set and the
      # selection of the configuration. A `configModule` of null makes
      # the composite take the configuration registered under its name.
      configuration =
        settings:
        compositeWith
          {
            type = "nixops4";
            settings =
              builtins.intersectAttrs {
                defaultPkgs = null;
                moduleImports = null;
                extraModuleImports = null;
                excludedDefaultModuleImports = null;
                tags = null;
                extraTags = null;
                excludedDefaultTags = null;
                ecosystemArgs = null;
              } settings
              // {
                configModule = settings.configModule or null;
              };
          }
          {
            ecosystemSrc = settings.ecosystemSrc or null;
            specialArgs =
              (if (settings.ecosystemArgs or null) != null then settings.ecosystemArgs else { }).specialArgs
                or { };
            cacheableOutputs = settings.cacheableOutputs or { };
          }
          [ ];

      integration = final.caisson.integrations.mkIntegration {
        name = "nixops4";
        class = upstreamClass;
        /**
          Builds a NixOps4 root from a root module, as the NixOps4
          `mkRoot` function takes it. The root is a composite and a
          deferred configuration of the `nixops4Component` class (see
          [Deferred configurations](lib.md#deferred-configurations)).

          The root is declared as `caisson.children.nixops4.nixops4`,
          and it is finalized when NixOps4 calls `rootFunction`. It
          gives its discovery program as a native root does.

          # Inputs

          Takes an attribute set with these attributes:

          `configModule` (Null | Module; default `null`)

          : The root component module, a root module as `mkRoot` takes
            them. When null, the configuration registered under its
            name in `configs/nixops4`. A configuration with nothing
            registered under its name is refused. A caisson top whose
            `mkLib` call passes no `name` is not refused when nothing is
            registered for the integration, and has no config module.
            Pass `configModule = { };` for none.

          `cacheableOutputs` (AttrSet; default `{ }`)

          : The outputs that a tool which evaluates the components
            ahead of time may cache, by member path, which is the names
            from the root joined with `.`. The value
            `{ "web.address" = [ "stdout" ]; }` lets a tool cache the
            `stdout` output of the `web` composite's `address` member.
            NixOps4 marks no output as secret, so no output is
            cacheable unless it is listed.

          `defaultPkgs` (Null | (AttrSet -> AttrSet); default `null`)

          : The package set selection for the root's components: a
            function that receives the package sets available, by
            package config name, and returns the set to run on.

          `ecosystemSrc` (Null | (AttrSet -> AttrSet); default `null`)

          : The NixOps4 flake, as a function of the dependencies passed
            to `mkLib`, such as `dependencies: dependencies.nixops4`.
            When null, it is resolved from the composition.

          `moduleImports` (Null | (Lib -> [Module]); default `null`)

          : The root's selection from
            `lib.caisson.modules.nixops4Component`, as a function of
            the library that the configuration is evaluated with. It
            replaces the default selection.

          `extraModuleImports` (Null | (Lib -> [Module]); default `null`)

          : Modules added to the selection, whichever it is.

          `excludedDefaultModuleImports` (Null | (Lib -> [Module]); default `null`)

          : Registered modules removed from the default selection for
            the root, matched by registry key, such as
            `lib: [ lib.caisson.modules.nixops4Component.<name> ]`. A
            module missing from the default selection is not an error.
            It removes nothing from `moduleImports`.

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
              cacheableOutputs? :: AttrSet;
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
            # The module of the root component, a root module as
            # NixOps4's `mkRoot` takes root modules. When absent, the
            # configuration registered under the configuration's name
            # (`lib.caisson.configs.nixops4.nixops4`). A configuration
            # with nothing registered under its name is refused. A
            # caisson top whose `mkLib` call passes no `name` is not
            # refused when nothing is registered for the integration,
            # and has no config module. Pass `configModule = { };` for
            # none. Further
            # modules of the class are selected with `moduleImports`,
            # from the registry.
            configModule ? null,
            # The outputs a tool that evaluates the components ahead of
            # time may cache, by member path, the names from the root
            # joined with `.`: `{ "web.address" = [ "stdout" ]; }`.
            # NixOps4 marks no output as secret, so none is cacheable
            # unless listed.
            cacheableOutputs ? { },
            # The package set the components of the root are evaluated
            # with: a function that receives the package sets available,
            # by package config name, and returns the set to run on.
            defaultPkgs ? null,
            # The NixOps4 flake: a function of the dependencies passed
            # to mkLib that returns it, `dependencies:
            # dependencies.nixops4`. When absent, resolved from the
            # composition's declarations.
            ecosystemSrc ? null,
            # The selection over the nixops4Component class of the
            # registry for the root, replacing the default of the
            # class.
            moduleImports ? null,
            # A selection added to that selection, whichever it is.
            extraModuleImports ? null,
            # Registered modules removed from the default selection of
            # the nixops4Component class for the root, matched by
            # registry key: a function of the configuration's lib,
            # `lib: [ lib.caisson.modules.nixops4Component.<name> ]`.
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
          [`mkConfiguration`](lib.md#lib.caisson.nixops4.mkConfiguration)
          with `ecosystemArgs`, which is merged over the composed call
          last. Its `ecosystemArgs.specialArgs` are the special
          arguments that every component gets, as `mkRoot` takes them
          for the root. They join those that caisson supplies, `lib`
          and `resourceProviderSystem`, and may not reuse those names.
          Every member gets them. The refusal of one of their names
          gives the name of this entry point.

          # Inputs

          Takes an attribute set with the attributes of
          `mkConfiguration`, and `ecosystemArgs`:

          `configModule` (Null | Module; default `null`)

          : As for `mkConfiguration`.

          `cacheableOutputs` (AttrSet; default `{ }`)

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

          : The arguments of the evaluator call, merged over the call
            that caisson composes.

          # Type

          ```
          mkConfigurationWithEcosystemArgs ::
            {
              configModule? :: Null | Module;
              cacheableOutputs? :: AttrSet;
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
            cacheableOutputs ? { },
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
      };
    in
    {
      caisson = (prev.caisson or { }) // {
        nixops4 =
          let
            prevNs = (prev.caisson or { }).nixops4 or { };
          in
          prevNs
          // integration.namespace
          // {
            types = (prevNs.types or { }) // integration.namespace.types;
          };
      };
    };

}
