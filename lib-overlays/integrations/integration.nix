# SPDX-License-Identifier: MIT
#
# The constructors of an integration (`mkIntegration`,
# `mkAltIntegration`), its option types, and the `caisson.children`
# options that declare its configurations as children.
{
  final,
  closure-lib,
  h,
}:
let
  inherit (h)
    childrenModuleFor
    childrenModuleOf
    childrenOptionsOf
    classOfModule
    configurationTypeOf
    configurationsOf
    findsModuleByName
    integrationsDeclaringIn
    integrationsIn
    integrationsOfLib
    moduleTypeOf
    showDefinitionFile
    topConfiguration
    typeOfFinalized
    typesOf
    ;
  inherit (final.caisson-core) isManifest;
  inherit (final.caisson-core.attrsets)
    genAttrs
    filterAttrs
    ;
  inherit (final.caisson-core.functions)
    functionArgs
    setFunctionArgs
    ;
in
{
  # The `mkTopConfiguration` of an integration: it takes the
  # arguments of `mkConfiguration`, finalizes the configuration
  # with no parent, and applies `top` to the manifest. It has the
  # argument pattern of `mkConfiguration`, so a reader of
  # `builtins.functionArgs` sees the same arguments.
  topConfiguration =
    top: mkConfiguration:
    setFunctionArgs (args: top (final.caisson-core.finalizeTop (mkConfiguration args))) (
      functionArgs mkConfiguration
    );

  # `findsModuleByName : (pattern -> configuration) -> bool`
  #
  # Whether an integration's `mkConfiguration` takes `configModule` as
  # optional. A constructor that takes it as optional finds the module
  # registered under the configuration's name. The result is true for
  # such a constructor, and false for one that requires `configModule`
  # or does not take it. It reads the argument pattern alone and calls
  # nothing. Where it holds, `mkIntegration` and `mkAltIntegration`
  # give the integration a `mkConfigurations`, built by
  # `configurationsOf`.
  findsModuleByName = mkConfiguration: (functionArgs mkConfiguration).configModule or false;

  # `configurationsOf : str -> (pattern -> configuration) -> (pattern -> attrsOf configuration)`
  #
  # The `mkConfigurations` of the integration `name`, built from its
  # `mkConfiguration`. It is a function that returns, by name, a
  # configuration for every configuration registered for the
  # integration (`lib.caisson.configs.<name>`, which is
  # `configs/<name>/<configuration>` in the conventional layout). It
  # builds each as `mkConfiguration` builds it without `configModule`.
  # The arguments apply to all of them. A flake that wants only some
  # of them, or a configuration that differs, declares those with
  # `mkConfiguration`. The function has `mkConfiguration`'s argument
  # pattern without `configModule`, and it refuses a call that passes
  # `configModule`. `mkIntegration` and
  # `mkAltIntegration` use it, keyed by the integration's name, for an
  # integration whose `mkConfiguration` passes `findsModuleByName`.
  configurationsOf =
    name: mkConfiguration:
    setFunctionArgs (
      args:
      if args ? configModule then
        throw ''
          lib.caisson.${name}.mkConfigurations gives every configuration the
          module registered under its name; pass `configModule` to
          lib.caisson.${name}.mkConfiguration for a configuration that takes
          another.
        ''
      else
        builtins.mapAttrs (_: _: mkConfiguration args) (final.caisson.configs.${name} or { })
    ) (builtins.removeAttrs (functionArgs mkConfiguration) [ "configModule" ]);

  # The class a module states it belongs to, or null where it
  # states none. A module states its class in one of two ways. A
  # module with `_class` states it as the module system reads it,
  # and a registered configuration (`lib.caisson.configs.<integration>.<name>`)
  # has the class of its integration as its `_class` (`keyedConfigs`
  # in lib-overlays/framework). A module read from the registry
  # (`lib.caisson.modules.<class>.<name>`) carries the class in its
  # key, `modules.<class>.<name>@<project>`, and the module that
  # entry wraps carries it in the key
  # `registered.modules.<class>.<name>@<project>` (`keyedModules` in
  # lib-overlays/framework). A module with both `_class` and such a
  # key states the class of its `_class`. A module registered in the
  # class generic states no class, since a module of any class may
  # import it. A function or a path states no class, because reading
  # one would call the function or import the file.
  classOfModule =
    module:
    let
      key = module.key or null;
      registered =
        if builtins.isString key then
          builtins.match "(registered\\.)?modules\\.([^.]+)\\..*@.*" key
        else
          null;
    in
    if !builtins.isAttrs module then
      null
    else if (module._class or null) != null then
      module._class
    else if registered != null && builtins.elemAt registered 1 != "generic" then
      builtins.elemAt registered 1
    else
      null;

  # The option type of a module of the class `class`: the
  # `deferredModule` type of nixpkgs, which refuses a definition
  # whose module states another class (`classOfModule`). A module
  # that states no class is taken as it is, and the module
  # evaluation it is imported into checks what it declares.
  moduleTypeOf =
    lib: class:
    let
      checked =
        loc: def:
        let
          stated = classOfModule def.value;
        in
        if stated == null || stated == class then
          def
        else
          throw ''
            The definition of `${lib.showOption loc}` in ${showDefinitionFile def.file} is a module of
            the class `${stated}`, and the option takes a module of the class `${class}`.
          '';
      # The module system rebuilds the type of an option from the
      # type it is declared with: `substSubModules` when it adds the
      # modules of the declaration, `typeMerge` when the option is
      # declared twice. Each rebuilt type checks the class again.
      classChecked =
        base:
        base
        // {
          description = "module of the class `${class}`";
          # Each definition is checked when the option is merged,
          # before the merged module is imported anywhere.
          merge =
            loc: defs:
            let
              checkedDefs = map (checked loc) defs;
              allChecked = builtins.foldl' (forced: def: builtins.seq def forced) null checkedDefs;
            in
            builtins.seq allChecked (base.merge loc checkedDefs);
          substSubModules = modules: classChecked (base.substSubModules modules);
          typeMerge =
            functor:
            let
              merged = base.typeMerge functor;
            in
            if merged == null then null else classChecked merged;
        };
    in
    classChecked lib.types.deferredModule;

  # The integration a plain function of `{ name, parent }` belongs
  # to, read from what finalizing it returned: the type of the
  # manifest, of the evaluations of a configuration evaluated per
  # system, or of the no evaluations such a configuration returns
  # where no system is in force (`caisson-core.isNoEvaluations`),
  # which hold its integration without evaluating any system. Null
  # where what it returned holds none.
  typeOfFinalized =
    finalized:
    if !builtins.isAttrs finalized then
      null
    else if
      isManifest finalized
      || final.caisson-core.isDeferred finalized
      || final.caisson-core.isNoEvaluations finalized
    then
      finalized.type
    else if finalized == { } then
      null
    else
      (builtins.head (builtins.attrValues finalized)).type or null;

  # The option type of a configuration of the integration
  # `integration`: what `lib.caisson.<integration>.mkConfiguration`
  # returns, called as a function of exactly `{ name, parent }`, or
  # a deferred configuration (`caisson-core.mkDeferredConfiguration`).
  # A configuration of another integration is refused when it is
  # finalized, with the option and the file that define it. A
  # configuration holds its integration as `type` before it is
  # finalized, so the type reads it there whatever systems are in
  # force, as it reads the type a deferred configuration states.
  # A plain function of `{ name, parent }` holds no `type`, so the
  # type reads its integration from what finalizing it returns
  # (`typeOfFinalized`), which holds the integration whatever
  # systems are in force.
  configurationTypeOf =
    lib: integration:
    let
      isConfiguration =
        value:
        (builtins.isFunction value || (builtins.isAttrs value && value ? __functor))
        &&
          functionArgs value == {
            name = false;
            parent = false;
          };
      refusal =
        loc: def: declared:
        let
          defined = ''
            `${lib.showOption loc}` in ${showDefinitionFile def.file}
            is defined with a ${declared} configuration, and the option takes a
            ${integration} configuration.'';
        in
        if (lib.caisson.${declared} or { }) ? childrenModule then
          ''
            ${defined} Declare it under `caisson.children.${declared}`.
          ''
        else
          ''
            ${defined} No integration of this library declares
            `caisson.children.${declared}`, so a ${declared} configuration
            cannot be nested in another configuration.
          '';
      checked =
        loc: def:
        let
          child = def.value;
        in
        def
        // {
          value =
            if isConfiguration child && child ? type then
              if child.type == integration then child else throw (refusal loc def child.type)
            else if isConfiguration child then
              { name, parent }:
              let
                finalized = child { inherit name parent; };
                declared = typeOfFinalized finalized;
              in
              if declared == null || declared == integration then finalized else throw (refusal loc def declared)
            else if child.type == integration then
              child
            else
              throw (refusal loc def child.type);
        };
    in
    lib.mkOptionType {
      name = "caissonConfiguration";
      description = "${integration} configuration (what `lib.caisson.${integration}.mkConfiguration` returns)";
      descriptionClass = "noun";
      check = value: isConfiguration value || final.caisson-core.isDeferredConfiguration value;
      merge = loc: defs: lib.mergeOneOption loc (map (checked loc) defs);
    };

  # The option types of the integration `name`, whose modules are of
  # the class `class`, built on the library of nixpkgs in `lib`:
  # `module` (`moduleTypeOf`) and `configuration`
  # (`configurationTypeOf`). `mkIntegration` publishes them as
  # `lib.caisson.<name>.types`, built on the library the
  # integration is composed into.
  typesOf =
    lib:
    { name, class }:
    {
      module = moduleTypeOf lib class;
      configuration = configurationTypeOf lib name;
    };

  # An integration that owns a module class, declared. The
  # declaration carries the entry points as pattern functions,
  # `mkConfiguration` and its `WithEcosystemArgs` variant, and the
  # result holds `namespace`, the value of `lib.caisson.<name>`: the
  # entry points, the class, the registration form `mkModule` bound to the
  # class, the option types `types` (`typesOf`) built from the
  # name and the class, `childrenModule`, and whatever
  # `extra` adds beside them (variants, and the composition an alt
  # over the class reads). The types in `extra.types` are added to
  # `types`. The overlay file writes the namespace under its key,
  # since the output attribute names of an overlay must not depend
  # on `final`. The namespace merges the one in `prev`, and so does
  # its `types`:
  #
  #   overlay = final: prev:
  #     let
  #       integration = final.caisson.integrations.mkIntegration { ... };
  #       prevNs = (prev.caisson or { }).nixos or { };
  #     in
  #     {
  #       caisson = (prev.caisson or { }) // {
  #         nixos = prevNs // integration.namespace // {
  #           types = (prevNs.types or { }) // integration.namespace.types;
  #         };
  #       };
  #     };
  mkIntegration =
    {
      name,
      class,
      mkConfiguration,
      mkConfigurationWithEcosystemArgs,
      # What a configuration of this integration that has no parent
      # returns, as a function of its finalized manifest. When
      # given, the integration has a `mkTopConfiguration`: it takes
      # the arguments of `mkConfiguration`, finalizes the
      # configuration with no parent, and applies this function to
      # the manifest. An integration whose configurations are always
      # children of other configurations gives none.
      top ? null,
      extra ? { },
    }:
    let
      mkModule = final.caisson-core.mkModule class;

      mkTopConfiguration = topConfiguration top mkConfiguration;
    in
    {
      namespace = {
        inherit
          mkConfiguration
          mkConfigurationWithEcosystemArgs
          mkModule
          # The class of the modules of its configurations, which
          # the registry of configurations states as the `_class` of
          # each configuration registered for the integration.
          class
          ;
        childrenModule = childrenModuleOf name;
      }
      // (
        if findsModuleByName mkConfiguration then
          { mkConfigurations = configurationsOf name mkConfiguration; }
        else
          { }
      )
      // (if top == null then { } else { inherit mkTopConfiguration; })
      // builtins.removeAttrs extra [ "types" ]
      // {
        types = typesOf final { inherit name class; } // (extra.types or { });
      };
    };

  # The module of the integration `name` that lets a configuration
  # declare child configurations of that integration. It declares
  # `caisson.children.<name>`, which takes what
  # `lib.caisson.<name>.mkConfiguration` returns and holds the
  # finished manifest, `caisson.exported.<name>`, which selects
  # those that it exports to its parent, and `caisson.exportNote.<name>`,
  # a sentence the caisson top records in the export record for
  # them. A configuration learns its name and
  # its parent from where it is declared, so the option finalizes
  # each entry when it is read, with its attribute name, such as
  # `laptop` in `caisson.children.nixos.laptop`, and the
  # manifest of the childless evaluation of its parent. The core module of caisson
  # declares these options for every integration of the composed
  # library (`childrenModuleOfLib`), whichever project added
  # it to `lib.caisson`, so a configuration evaluated over that
  # library imports this module beside it only to declare the
  # options twice.
  childrenModuleOf = name: childrenModuleFor [ name ];

  # The module that declares the options `childrenModuleOf`
  # declares, for several integrations at once.
  childrenModuleFor = names: {
    key = "caisson-children:${builtins.concatStringsSep "," names}";
    imports = [
      (
        { lib, ... }:
        let
          exported = lib.types.functionTo (lib.types.lazyAttrsOf lib.types.raw);
          byName = genAttrs names (name: childrenOptionsOf { inherit lib exported; } name);
          setting = setting: builtins.mapAttrs (_: options: options.${setting}) byName;
        in
        {
          options.caisson = {
            children = setting "children";
            exported = setting "exported";
            exportNote = setting "exportNote";
          };
        }
      )
    ];
  };

  # The options `caisson.children.<name>`,
  # `caisson.exported.<name>`, and `caisson.exportNote.<name>` of the
  # integration `name`, in a configuration evaluated over the given
  # `lib`, by setting. Each entry of
  # `children` has the configuration type of the integration
  # (`configurationTypeOf`), built on that `lib`.
  # A library that composes the integration publishes the same type
  # as `lib.caisson.<name>.types.configuration`. The module system
  # builds the type of an option when the value of the option is
  # read, and caisson reads the configurations of an
  # integration only where a module defines them
  # (`integrationsDeclaringIn`). `exported` is the type of
  # `exported`, the same for every integration.
  childrenOptionsOf =
    { lib, exported }:
    name:
    let
      manifest = lib.caisson-core.evalManifest;
      what = childName: "`caisson.children.${name}.${childName}`";
      finalize =
        childName: child:
        let
          # A deferred configuration is held as an entry, finalized
          # when its args are supplied.
          finalized =
            (
              if lib.caisson-core.isDeferredConfiguration child then
                lib.caisson-core.deferChild
              else
                lib.caisson-core.finalizeChild
            )
              {
                name = childName;
                what = what childName;
                parent = manifest.childlessManifest;
              }
              child;
        in
        if manifest == null then
          throw ''
            ${what childName} is declared in a module evaluation that carries no manifest
            (`lib.caisson-core.evalManifest` is null there). A child configuration is
            finalized with the manifest of its parent, so the module evaluation that
            declares `${childName}` cannot finalize it.
          ''
        else if manifest.childless then
          throw ''
            ${what childName} was read in the childless evaluation of the ${manifest.type}
            configuration. Its child configurations get the result of that evaluation. The childless evaluation
            leaves out the child configurations of the ${manifest.type}
            configuration, so `${childName}` has no value there. A child configuration
            got `${childName}` through its parent, or it got a value of the
            ${manifest.type} configuration whose definition reads `${childName}`.
            Guard such a definition with `!lib.caisson-core.evalManifest.childless`.
            The child configurations then get the value without that definition.
          ''
        else
          finalized;
    in
    {
      exported = lib.mkOption {
        type = exported;
        default = configurations: configurations;
        defaultText = lib.literalMD "every configuration declared";
        description = ''
          Function that selects which of the child ${name} configurations
          of this configuration it exports to its parent. Receives
          `caisson.children.${name}` and returns the subset to
          export; `_: { }` exports none. Each value it returns is one
          of the configurations it receives, under the name that
          configuration is exported under, and any other value is
          refused. The configurations each selected
          configuration exports are exported with it. The registry
          entries of a child configuration are not exported: the
          registry selectors of the caisson top choose those.
        '';
      };
      exportNote = lib.mkOption {
        type = lib.types.nullOr lib.types.str;
        default = null;
        example = "office NixOS configurations take the site prefix; lab NixOS configurations are not deployed from this flake";
        description = ''
          A sentence saying what `caisson.exported.${name}` does to the
          ${name} configurations it exports, for a selector that does
          more than export every configuration unchanged. The caisson top
          records it in the export record (`exportRecord` of the
          manifest it publishes) for each name in `configurations`
          published from those configurations, with the notes of the configurations nested in this configuration.
        '';
      };
      children = lib.mkOption {
        type = lib.types.attrsOf (configurationTypeOf lib name);
        default = { };
        apply = builtins.mapAttrs finalize;
        description = ''
          The child ${name} configurations of this
          configuration, by name: each is what
          `lib.caisson.${name}.mkConfiguration` returns, and reads
          back as its manifest. The manifest is finalized with the attribute
          name of the entry, such as `laptop` in `caisson.children.${name}.laptop`,
          and with this configuration as its parent. A child configuration
          sees this configuration without its child configurations, so a
          definition that reads one of them is guarded
          with `!lib.caisson-core.evalManifest.childless`.

          An entry under `lib.mkIf` whose condition is false is left out,
          as in any `attrsOf` option. The names of the entries depend on
          their conditions, so a condition must not depend on those
          names, or it recurses infinitely. A condition that reads
          `caisson.children.${name}` depends on them. So does a
          condition that reads the children of another integration
          when a condition of one of those children reads
          `caisson.children.${name}`.
        '';
      };
    };

  # The integrations of a composed library that own their
  # configurations: the names under `lib.caisson` whose value has the
  # `childrenModule` that `mkIntegration` publishes. An alt
  # integration has none, since its configurations are declared
  # under the integration it evaluates the class of. The registries
  # are left out, since reading `lib.caisson.configs` checks the
  # registry against the integrations of the library. A project adds
  # an integration with a library overlay that sets
  # `lib.caisson.<name>` to the `namespace` of `mkIntegration`.
  integrationsOfLib =
    lib:
    let
      registries = [
        "modules"
        "configs"
        "libOverlays"
        "pkgOverlays"
        "evalDataDirs"
        "sourceDirs"
      ];
    in
    builtins.filter (
      name:
      !(builtins.elem name registries)
      && (
        let
          value = lib.caisson.${name};
        in
        builtins.isAttrs value && value ? childrenModule
      )
    ) (builtins.attrNames lib.caisson);

  # The module that declares `caisson.children`, `caisson.exported`,
  # and `caisson.exportNote` for every integration of this library, which the core module of caisson
  # imports in every configuration evaluated over the library. It is
  # a value of the library, so the integrations are found once for
  # each composed library and not once for each evaluation, and it
  # is one module for all of them, as one module costs the module
  # system less than a module for each.
  childrenModuleOfLib = childrenModuleFor (integrationsOfLib final);

  # The classes of the configurations of the integrations of this
  # library, each once: the `class` of each integration that
  # `integrationsOfLib` finds. These are the keys an option keyed by
  # the class of a configuration takes
  # (modules/generic/caisson/classKeys.nix).
  configurationClasses = final.lists.unique (
    builtins.concatMap (
      name:
      let
        class = final.caisson.${name}.class or null;
      in
      if builtins.isString class then [ class ] else [ ]
    ) (integrationsOfLib final)
  );

  # The integrations whose configurations a configuration can
  # declare as child configurations: those whose `childrenModule` its modules
  # import, read from its options: the names under
  # `caisson.children`.
  integrationsIn = options: builtins.attrNames (options.caisson.children or { });

  # Of `integrationsIn options`, the integrations whose
  # `caisson.children.<integration>` a module of the configuration
  # defines. Those are the integrations whose option holds a
  # definition beside its declared default `{ }`. Such an option has a
  # highest priority below 1500, the priority of an option default.
  # Where a module defines the option with that priority, as
  # `lib.mkOptionDefault` does, the option instead has more than one
  # definition, the declared default among them. The others hold no
  # configurations, so neither their configurations nor their
  # `exported` selector is read, which spares merging those options in
  # every configuration for every integration the configuration could
  # hold. Reading the priority and the definitions merges no value.
  integrationsDeclaringIn =
    options:
    builtins.filter (
      name:
      let
        option = options.caisson.children.${name};
      in
      option.highestPrio < 1500 || builtins.length option.definitionsWithLocations > 1
    ) (integrationsIn options);

  # The child configurations of an evaluated configuration,
  # by integration and then name, as the `children` an
  # integration's `evaluate` returns: the values of its
  # `caisson.children.<integration>` options, which finalize
  # each entry when read. An integration with none declared is left
  # out.
  childrenOf =
    { options, config }:
    filterAttrs (_: declared: declared != { }) (
      genAttrs (integrationsDeclaringIn options) (name: config.caisson.children.${name})
    );

  # The declarations of the child configurations that the
  # configuration evaluated over `lib` declares, by integration and
  # then name, in the shape
  # of `childrenOf`: for each child its `declaration`, the inputs of
  # its evaluation (`mkModuleConfiguration`), and for a child
  # evaluated per system its declaration by system. A deferred child
  # and a child whose manifest records no declaration have null.
  #
  # Each child is finalized as `caisson.children.<integration>`
  # finalizes it, with the childless manifest of this configuration
  # as its parent, from the merged definitions of that option, and
  # only its declaration is read. So the declarations are read in
  # the childless evaluation too, and reading them evaluates no child.
  # A child configuration reads the declarations of its siblings
  # from its parent, the childless manifest.
  childDeclarationsOf =
    { options, lib }:
    let
      manifest = lib.caisson-core.evalManifest;
      parent = if manifest.childless then manifest else manifest.childlessManifest;
      declarationOf =
        finalized:
        if lib.caisson-core.isManifest finalized then
          finalized.declaration or null
        else
          builtins.mapAttrs (_: evaluation: evaluation.declaration or null) finalized;
      declarationsOf =
        name:
        let
          option = options.caisson.children.${name};
        in
        builtins.mapAttrs (
          childName: child:
          if lib.caisson-core.isDeferredConfiguration child then
            null
          else
            declarationOf (
              lib.caisson-core.finalizeChild {
                name = childName;
                what = "`caisson.children.${name}.${childName}`";
                inherit parent;
              } child
            )
        ) (option.type.merge option.loc option.definitionsWithLocations);
    in
    filterAttrs (_: declared: declared != { }) (
      genAttrs (integrationsDeclaringIn options) declarationsOf
    );

  # An integration that evaluates a class another integration
  # owns, declared: `over` is the owning integration, read
  # through the lib (`final.caisson.nixos`), and the class and its
  # registration form belong to that integration; the entry points
  # build on the composition that integration publishes, so the
  # evaluators cannot express different configurations from the
  # same arguments. The result is the value of `lib.caisson.<name>`:
  # the entry points, the `class` and the `types` of the owner,
  # `mkConfigurations` where the `mkConfiguration` given here finds
  # its module under the configuration's name, as for `mkIntegration`
  # but keyed by `name` (`configs/<name>/<configuration>`),
  # `mkTopConfiguration` where `top` is given, built from `top` and
  # the `mkConfiguration` given here, and the other attributes of
  # `extra`. The types in `extra.types` are added to the owner's
  # `types`, as `mkIntegration` adds them. It holds no `mkModule` and
  # no class declaration.
  mkAltIntegration =
    {
      # This integration's name, such as `nixos-minimal`. It is the
      # integration's key under `lib.caisson`, and the registry of
      # configurations holds its configurations under it.
      name,
      over,
      mkConfiguration,
      mkConfigurationWithEcosystemArgs,
      # As for `mkIntegration`.
      top ? null,
      extra ? { },
    }:
    assert builtins.isAttrs over && over ? mkModule;
    {
      inherit mkConfiguration mkConfigurationWithEcosystemArgs;
      # Its modules are of the class of the owner, and its
      # configurations are configurations of the owner.
      inherit (over) class;
    }
    // (
      if findsModuleByName mkConfiguration then
        { mkConfigurations = configurationsOf name mkConfiguration; }
      else
        { }
    )
    // (if top == null then { } else { mkTopConfiguration = topConfiguration top mkConfiguration; })
    // builtins.removeAttrs extra [ "types" ]
    // {
      types = over.types // (extra.types or { });
    };
}
