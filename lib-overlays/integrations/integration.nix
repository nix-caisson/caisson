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
  # argument pattern of `mkConfiguration`, so
  # `caisson-core.functions.functionArgs` gives the same arguments. It is a
  # functor, so `builtins.functionArgs` refuses it.
  topConfiguration =
    top: mkConfiguration:
    setFunctionArgs (args: top (final.caisson-core.finalizeTop (mkConfiguration args))) (
      functionArgs mkConfiguration
    );

  /**
    Whether an integration's `mkConfiguration` finds its module under
    the configuration's name.

    The result is true when `mkConfiguration` takes `configModule` as
    optional, and false when it requires `configModule` or does not
    take it. It inspects the argument pattern with
    `caisson-core.functions.functionArgs`, which also takes a functor,
    and calls nothing.
    [`mkIntegration`](lib-caisson-integrations.md#lib.caisson.integrations.mkIntegration)
    and
    [`mkAltIntegration`](lib-caisson-integrations.md#lib.caisson.integrations.mkAltIntegration)
    give an integration whose `mkConfiguration` passes it a
    `mkConfigurations`, built by
    [`configurationsOf`](lib-caisson-integrations.md#lib.caisson.integrations.configurationsOf).

    # Inputs

    `mkConfiguration`

    : An integration's entry point, a pattern function.

    # Type

    ```
    findsModuleByName :: (AttrSet -> a) -> Bool
    ```
  */
  findsModuleByName = mkConfiguration: (functionArgs mkConfiguration).configModule or false;

  /**
    Builds the `mkConfigurations` of an integration whose
    `mkConfiguration` finds its module under the configuration's name.

    `configurationsOf name mkConfiguration` returns a function with
    `mkConfiguration`'s argument pattern without `configModule`. Called
    with arguments, it returns, by name, a configuration for each
    configuration registered for the integration
    (`lib.caisson.configs.<name>`, which is
    `configs/<name>/<configuration>` in the conventional layout). It
    builds each as `mkConfiguration` builds it from those arguments,
    so each configuration has the module registered under its name.
    The arguments apply to all of them. For only some of them, or for
    a configuration that differs, a flake declares those with
    `mkConfiguration`. The function refuses a call that passes
    `configModule`.

    `mkIntegration` and `mkAltIntegration` give the integration they
    build `mkConfigurations = configurationsOf name mkConfiguration`
    when
    [`findsModuleByName`](lib-caisson-integrations.md#lib.caisson.integrations.findsModuleByName)
    `mkConfiguration` is true, with the integration's name as `name`. An
    integration written without them can give itself the same
    `mkConfigurations` with `findsModuleByName` and `configurationsOf`.

    # Inputs

    `name`

    : The integration's name, its key under `lib.caisson`.

    `mkConfiguration`

    : The integration's entry point, a pattern function.

    # Type

    ```
    configurationsOf ::
      String -> (AttrSet -> Configuration) -> AttrSet -> AttrSet
    ```

    # Examples

    In a project that registers `configs/nixos/laptop` and
    `configs/nixos/nas-1`:

    ```nix
    configurationsOf "nixos" lib.caisson.nixos.mkConfiguration { }
    => {
      laptop = lib.caisson.nixos.mkConfiguration { };
      nas-1 = lib.caisson.nixos.mkConfiguration { };
    }
    ```
  */
  configurationsOf =
    name: mkConfiguration:
    setFunctionArgs (
      args:
      if args ? configModule then
        throw ''
          caisson.${name}: `mkConfigurations` gives every configuration the
          module registered under its name; pass `configModule` to
          `lib.caisson.${name}.mkConfiguration` for a configuration that takes
          another.
        ''
      else
        builtins.mapAttrs (_: _: mkConfiguration args) (final.caisson.configs.${name} or { })
    ) (builtins.removeAttrs (functionArgs mkConfiguration) [ "configModule" ]);

  /**
    The class that a module states, or null for a module that states
    none. An integration that checks modules uses it.

    A module with `_class` states that class. A registered
    configuration (`lib.caisson.configs.<integration>.<name>`) has its
    integration's class as its `_class`. A module taken from the
    registry (`lib.caisson.modules.<class>.<name>`) states the class in
    its key, `modules.<class>.<name>@<project>`, and the module that
    the registry entry wraps states it in the key
    `registered.modules.<class>.<name>@<project>`. A module with both
    `_class` and such a key states the class in its `_class`. A module
    registered in the class `generic` states no class, since a module
    of any class may import it. A function or a path states no class,
    since finding its class would call the function or import the file.

    # Inputs

    `module`

    : The module whose class to return.

    # Type

    ```
    classOfModule :: Module -> Null | String
    ```

    # Examples

    ```nix
    classOfModule lib.caisson.modules.nixos.default
    => "nixos"
    classOfModule { _class = "homeManager"; }
    => "homeManager"
    classOfModule ./module.nix
    => null
    ```
  */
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

  /**
    The integration that a configuration belongs to, taken from what
    calling it returned, so an option can refuse a configuration of
    the wrong integration.

    The integration is the `type` of a manifest, of a deferred entry,
    of a per-system configuration's evaluation results, or of what a
    per-system configuration returns where no system is in force (see
    [`lib.caisson.mkConfiguration`](lib-caisson.md#lib.caisson.mkConfiguration)).
    Finding it evaluates no system. It returns null for any other
    value. The configuration option type uses it to find which
    integration a plain function of `{ name, parent }` belongs to.

    # Inputs

    `finalized`

    : What calling a configuration with `{ name, parent }` returned.

    # Type

    ```
    typeOfFinalized :: a -> Null | String
    ```
  */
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
  # finalized, so the type takes it from there whatever systems are in
  # force, as it takes the type a deferred configuration states.
  # A plain function of `{ name, parent }` holds no `type`, so the
  # type takes its integration from what finalizing it returns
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

  /**
    Builds an integration's option types, which
    [`mkIntegration`](lib-caisson-integrations.md#lib.caisson.integrations.mkIntegration)
    publishes as `lib.caisson.<name>.types`.

    `typesOf lib { name, class }` gives the option types of the
    integration `name`, whose modules are of the class `class`, built
    on the nixpkgs library in `lib`.

    - `module` is the nixpkgs `deferredModule` type, which refuses a
      definition whose module states another class
      ([`classOfModule`](lib-caisson-integrations.md#lib.caisson.integrations.classOfModule)).
      A module that states no class is taken as it is, and the module
      evaluation it is imported into checks what it declares.
    - `configuration` is the type of a configuration or a deferred
      configuration of `name`, which refuses a configuration of another
      integration when it is finalized
      ([`typeOfFinalized`](lib-caisson-integrations.md#lib.caisson.integrations.typeOfFinalized)).

    `mkIntegration` builds them on the library that the integration is
    composed into, and
    [Integration namespaces](lib.md#integration-namespaces) describes
    how they check a definition.

    # Inputs

    `lib`

    : A library that includes the nixpkgs library.

    The second argument is an attribute set with these attributes:

    `name` (String; _required_)

    : The integration's name.

    `class` (String; _required_)

    : The module class of the integration's modules.

    # Type

    ```
    typesOf ::
      Lib
      -> { name :: String; class :: String; }
      -> { module :: OptionType; configuration :: OptionType; }
    ```
  */
  typesOf =
    lib:
    { name, class }:
    {
      module = moduleTypeOf lib class;
      configuration = configurationTypeOf lib name;
    };

  /**
    Builds an integration's namespace, such as `lib.caisson.nixos`,
    from a declaration of its module class and its entry points. The
    guide
    [Writing an integration](../guides/writing-an-integration.md#mkintegration)
    walks through one.

    `mkIntegration` builds an integration that owns a module class.
    The result has the attribute `namespace`, the value to publish as
    `lib.caisson.<name>`. It contains `class`, `mkConfiguration`,
    `mkConfigurationWithEcosystemArgs`, `mkModule`, `types`, and
    `childrenModule`. It also contains `mkConfigurations` when
    `mkConfiguration` takes `configModule` as optional,
    `mkTopConfiguration` when the declaration gives `top`, and each
    attribute of `extra`. The integration sections of the
    [Library Reference](lib.md#integration-namespaces) link here for
    the members that every integration has.

    - `class` is the `class` given in the declaration. The registry of
      configurations states it as the `_class` of each configuration
      registered for the integration.
    - `mkConfiguration` and `mkConfigurationWithEcosystemArgs` come
      from the declaration. Each is a pattern function that hands the
      admitted arguments to the integration's configuration
      constructor, such as one built with
      [`mkModuleConfiguration`](lib-caisson-integrations.md#lib.caisson.integrations.mkModuleConfiguration).
      The `mkConfiguration` pattern names the arguments that the entry
      point takes. They are drawn from `ecosystemSrc`, `configModule`,
      `moduleImports`, `extraModuleImports`,
      `excludedDefaultModuleImports`, `tags`, `extraTags`,
      `excludedDefaultTags`, and `defaultPkgs`, plus the few arguments
      its ecosystem adds. An integration that resolves no ecosystem
      source (`structural`, `nemacs`, `caisson-facter`, and `nix-unit`)
      takes no `ecosystemSrc`. colmena takes its hive as `hive` and has
      no `configModule`. A package config runs on no package set, so
      `nixpkgs` takes no `defaultPkgs`. A package config of the
      nixpkgs integration records no declaration and takes no tags.
      The required arguments are bare, and the others default to
      `null`. A comment beside each argument says what it is, and the
      `at` line of the Nix argument error points to that block.
    - The `WithEcosystemArgs` variant repeats the entry point pattern
      and adds `ecosystemArgs`. `ecosystemArgs` is merged over the
      composed call before evaluating, so the caller can set or
      replace anything that the evaluator takes.
    - `mkModule` is
      [`lib.caisson.mkModule`](lib-caisson.md#lib.caisson.mkModule)
      bound to `class`. A module registered with it states the class.
    - `mkConfigurations` is built by
      [`configurationsOf`](lib-caisson-integrations.md#lib.caisson.integrations.configurationsOf).
      It takes the `mkConfiguration` arguments without `configModule`.
      It returns, by name, a configuration for each configuration
      registered for the integration (`lib.caisson.configs.<name>`),
      built as `mkConfiguration` builds it without `configModule`. So
      each returned configuration has the module registered under its
      name. A call that passes `configModule` is refused.
    - `mkTopConfiguration` takes the same arguments as
      `mkConfiguration`, and its argument pattern is the pattern that
      `mkConfiguration` has. It finalizes the configuration with no
      parent, with
      [`lib.caisson.finalizeTop`](lib-caisson.md#lib.caisson.finalizeTop),
      and applies `top` to the manifest.
    - `types` contains `module`, the option type of a module of
      `class`, and `configuration`, the option type of a configuration
      of `name`. They come from
      [`typesOf`](lib-caisson-integrations.md#lib.caisson.integrations.typesOf).
      The types in `extra.types` are added beside them.
    - `childrenModule` is the module that lets a configuration declare
      child configurations of this integration. It declares
      `caisson.children.<name>`, `caisson.exported.<name>`, and
      `caisson.exportNote.<name>`. caisson's `core` module declares
      these options for every integration in the composed library,
      through
      [`childrenModuleOfLib`](lib-caisson-integrations.md#lib.caisson.integrations.childrenModuleOfLib).
      That includes an integration written outside caisson whose
      library overlay sets `lib.caisson.<name>` to this namespace.
      Importing `childrenModule` into an evaluation that imports the
      `core` module therefore declares its options a second time. An
      evaluation without the `core` module declares the options by
      importing `childrenModule`.

    The constructor returns values, not an overlay, because the
    attribute names that an overlay produces must not depend on
    `final`. The overlay file writes the key itself, as the example
    shows. The example merges the namespace over what an earlier
    overlay put under its name, so an attribute that the earlier
    overlay added stays beside the integration's attributes. It merges
    `types` the same way, so a type an earlier overlay added stays
    beside `module` and `configuration`.

    # Inputs

    Takes an attribute set with these attributes:

    `name` (String; _required_)

    : The namespace, `lib.caisson.<name>`.

    `class` (String; _required_)

    : The module class that this integration owns.

    `mkConfiguration` (AttrSet -> a; _required_)

    : The entry point, a pattern function.

    `mkConfigurationWithEcosystemArgs` (AttrSet -> a; _required_)

    : The entry point with the same pattern plus `ecosystemArgs`.

    `top` (Null | (AttrSet -> b); default `null`)

    : What a configuration of this integration that has no parent
      returns, as a function of its finalized manifest. An integration
      whose configurations are always children of other configurations
      gives none, and has no `mkTopConfiguration`.

    `extra` (AttrSet; default `{ }`)

    : Further members of the namespace: the attributes that a
      declaration cannot generate, such as a variant entry point, an
      adapter, or the composition that an alternative integration over
      this class builds on.

    # Type

    ```
    mkIntegration ::
      {
        name :: String;
        class :: String;
        mkConfiguration :: AttrSet -> a;
        mkConfigurationWithEcosystemArgs :: AttrSet -> a;
        top? :: Null | (AttrSet -> b);
        extra? :: AttrSet;
      }
      -> { namespace :: AttrSet; }
    ```

    # Examples

    ```nix
    overlay =
      final: prev:
      let
        integration = final.caisson.integrations.mkIntegration {
          # ...
        };
        prevNs = (prev.caisson or { }).nixos or { };
      in
      {
        caisson = (prev.caisson or { }) // {
          nixos =
            prevNs
            // integration.namespace
            // {
              types = (prevNs.types or { }) // integration.namespace.types;
            };
        };
      };
    ```
  */
  mkIntegration =
    {
      name,
      class,
      mkConfiguration,
      mkConfigurationWithEcosystemArgs,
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
  # a sentence the top configuration records in the export record for
  # them. A configuration gets its name and
  # its parent from where it is declared, so the option finalizes
  # each entry when it is forced, with its attribute name, such as
  # `laptop` in `caisson.children.nixos.laptop`, and the
  # manifest of the childless evaluation of its parent. The core module of caisson
  # declares these options for every integration of the composed
  # library (`childrenModuleOfLib`), whichever project added
  # it to `lib.caisson`, so a configuration evaluated over that
  # library imports this module beside it only to declare the
  # options twice.
  childrenModuleOf = name: childrenModuleFor [ name ];

  /**
    A single module that declares the children options of several
    integrations, so a configuration can declare
    [nested configurations](../concepts/nested-configurations.md) of
    them.

    For each integration it declares `caisson.children.<integration>`,
    `caisson.exported.<integration>`, and
    `caisson.exportNote.<integration>`. The module is keyed
    `caisson-children:<names>`, with the names joined by commas. The
    caisson `core` module imports
    [`childrenModuleOfLib`](lib-caisson-integrations.md#lib.caisson.integrations.childrenModuleOfLib),
    which is `childrenModuleFor` applied to the integrations of the
    composed library.

    # Inputs

    `names`

    : The integration names.

    # Type

    ```
    childrenModuleFor :: [String] -> Module
    ```
  */
  childrenModuleFor = names: {
    _file = ./integration.nix;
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
  # forced, and caisson forces the configurations of an
  # integration only where a module defines them
  # (`integrationsDeclaringIn`). `exported` is the type of
  # `exported`, the same for every integration.
  childrenOptionsOf =
    { lib, exported }:
    name:
    let
      manifest = lib.caisson-core.evalManifest;
      what = childName: "The configuration `caisson.children.${name}.${childName}`";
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
        if childName == "" then
          throw ''
            configurations.${name}: the configuration declared as `caisson.children.${name}.""`
            is named ``, and a configuration name may not be empty.
            Declare it under a name that is not empty.
          ''
        else if manifest == null then
          throw ''
            ${what childName} is declared in a module evaluation that carries no manifest
            (`lib.caisson.evalManifest` is null there). A child configuration is
            finalized with the manifest of its parent, so the module evaluation that
            declares `${childName}` cannot finalize it.
          ''
        else if manifest.childless then
          throw ''
            ${what childName} was forced in the childless evaluation of the ${manifest.type}
            configuration. Its child configurations get the result of that evaluation. The childless evaluation
            leaves out the child configurations of the ${manifest.type}
            configuration, so `${childName}` has no value there. A child configuration
            got `${childName}` through its parent, or it got a value of the
            ${manifest.type} configuration whose definition uses `${childName}`.
            Guard such a definition with `!lib.caisson.evalManifest.childless`.
            The child configurations then get the value without that definition.
          ''
        else
          finalized;
    in
    {
      exported = lib.mkOption {
        type = exported;
        default = configurations: configurations;
        defaultText = lib.literalMD "`configurations: configurations`, every configuration declared";
        example = lib.literalExpression "_: { }";
        description = ''
          This selector chooses which of the configurations declared
          under `caisson.children.${name}` this configuration passes up
          to its parent, and so which ones the top configuration publishes.
          Each integration has such a selector,
          `caisson.exported.<integration>`.

          Each value the selector returns is one of the configurations
          it receives, under the name that configuration is exported
          under. Any other value is refused, including a configuration
          that shares a name with a declared configuration but belongs
          to another integration or is nested elsewhere. A child
          configuration exports, in turn, the configurations nested in
          it that its selectors choose. The top configuration therefore
          receives the configurations nested however deep without any
          further declaration. A child configuration has the same
          registries as the top configuration, and it exports none of their entries to its
          parent. The registry selectors in the top configuration,
          `caisson.modules.<class>.exported`,
          `caisson.libOverlays.exported`,
          `caisson.pkgOverlays.exported`,
          `caisson.evalDataDirs.exported`, and
          `caisson.sourceDirs.exported`, decide which entries the
          project exports. A selector or an `export.enabled` set in a
          child configuration has no effect on what the project exports.
          The top configuration gathers checks from the manifest of each
          configuration nested in it other than a deferred configuration
          or a configuration nested in a deferred configuration.

          The selected configurations are exported to the parent, each
          with its path. The top configuration publishes them in its
          `configurations` output, as `configurations.<integration>.<name>`,
          with names made from the paths. The `configurations` output
          holds configurations by integration and name, as the `modules`
          output holds modules by class and name. The top configuration then
          derives a compatibility output from `configurations` for each
          integration that declares one, such as `nixosConfigurations`,
          where `nixos-rebuild` looks for configurations. Each value in a compatibility
          output is the value in `configurations` that it is derived
          from. An integration declares its compatibility output in its
          upstream mapping, `upstream` in its
          [`exportsTo`](./lib-caisson-integrations.md#lib.caisson.integrations.mkModuleConfiguration).
          An integration with no upstream mapping publishes its
          configurations in `configurations` alone. For example, this
          declaration

          ```nix
          { lib, ... }:
          {
            # The NixOS configuration registered as `configs/nixos/laptop`.
            caisson.children.nixos.laptop = lib.caisson.nixos.mkConfiguration { };
          }
          ```

          publishes `configurations.nixos.laptop` from a flake-parts or
          structural top configuration, and `nixosConfigurations.laptop` as the
          same value. The selector decides what both outputs hold. No
          other selector applies to configurations, since the outputs of the
          top configuration are the only place a configuration is published.
          A name that no other configuration of the integration has is
          published as it is. Names that collide gain the
          segments that tell them apart, from the segment nearest the
          top configuration: `host-1` declared in the structural configurations
          `a` and `b` is published as `a/host-1` and `b/host-1`, and a
          configuration evaluated for more than one system as
          `x86_64-linux/laptop` and `aarch64-linux/laptop`.
          Configurations that still share a name are refused, with their
          paths. An integration may give its configurations a different
          name first: a home-manager configuration declared as
          `caisson.children.home-manager.alice` in the NixOS
          configuration `laptop` is published as
          `configurations.home-manager."alice@laptop"` and
          `homeConfigurations."alice@laptop"`.

          An error in a nested configuration fails only some outputs, and
          an error in the structure of the configuration tree fails them
          all. [Error scope](#error-scope) lists the errors of each kind.

          `_: { }` exports none of the configurations, and a selector
          returning a subset exports those. The selection is made in the
          full evaluation, which holds the configurations. It is absent
          from the result of the childless evaluation, and from an
          evaluation result that has no manifest. Some compatibility
          outputs hold a single value, such as `colmenaHive`,
          `formatter`, `topology`, and `nixops4`. Such an output takes
          the one configuration exported to it and refuses a second one.
          `caisson.exported.treefmt-nix = cs: { inherit (cs) formatter; };`
          chooses the treefmt-nix configuration that `formatter` holds.

          The top configuration records what it published in the export
          record. The export record is the `exportRecord` attribute in
          the manifest that the top configuration publishes as
          `caisson.manifest`, and it is keyed as the outputs are. The
          entry for a name in `configurations` holds:

          - the path to the configuration, as attribute names from the
            top configuration down;
          - the sentences that say how the name was formed;
          - the positions of the code that made the name, including the
            file that defines this selector when it is not left as its
            default. For a module imported from a directory, that file
            is `default.nix` in the directory. The position for a
            selector has no line number, since Nix gives no position for
            a function.
            [`recordOf`](./lib-caisson-integrations.md#lib.caisson.integrations.recordOf)
            says more.

          The entry for a name in a compatibility output holds the same
          path to the configuration and the path in `configurations`
          that its value is derived from, such as
          `[ "configurations" "nixos" "laptop" ]` for
          `nixosConfigurations.laptop`.
        '';
      };
      exportNote = lib.mkOption {
        type = lib.types.nullOr lib.types.str;
        default = null;
        example = "office configurations carry the site prefix; lab ones stay unpublished";
        description = ''
          This option holds a sentence for the export record that says
          what this configuration's `caisson.exported.${name}` selector
          does to the configurations it exports.

          It is for a selector that does more than export every
          configuration unchanged. The top configuration adds it to the notes
          in the export record entry for each name in `configurations`
          published from those configurations, after the notes from
          their child configurations:

          ```nix
          { lib, ... }:
          {
            # The NixOS configurations registered as `configs/nixos/nas-1` and
            # `configs/nixos/lab-3`.
            caisson.children.nixos = {
              nas-1 = lib.caisson.nixos.mkConfiguration { };
              lab-3 = lib.caisson.nixos.mkConfiguration { };
            };
            caisson.exported.nixos =
              configurations:
              lib.mapAttrs' (name: lib.nameValuePair "office-''${name}") (
                lib.filterAttrs (name: _: !lib.hasPrefix "lab-" name) configurations
              );
            caisson.exportNote.nixos =
              "office configurations carry the site prefix; lab ones stay unpublished";
          }
          ```

          This module publishes `configurations.nixos.office-nas-1` and
          `nixosConfigurations.office-nas-1`, and the export record entry
          for `configurations.nixos.office-nas-1` holds the note.
        '';
      };
      children = lib.mkOption {
        type = lib.types.attrsOf (configurationTypeOf lib name);
        default = { };
        apply = builtins.mapAttrs finalize;
        description = ''
          A configuration declares the `${name}` configurations nested in
          it with this option. Each integration has one such option,
          such as `caisson.children.nixos` for NixOS configurations. See
          [Nested configurations](../concepts/nested-configurations.md).

          The option holds the child configurations of the integration
          that this configuration declares, by attribute name. An
          integration declares the option in its module,
          `lib.caisson.<integration>.childrenModule`. For every
          integration in the composed library, caisson's `core` module
          declares it instead, through a module shared by all of them
          (`lib.caisson.integrations.childrenModuleOfLib`). That
          includes an integration that a project adds to `lib.caisson`
          from its library overlay. An entry is set to what
          `mkConfiguration` from that integration returns, which is
          called as a function of `{ name, parent }`. Reading the entry
          gives the finished manifest for that child configuration:

          ```nix
          { config, lib, ... }:
          {
            caisson.children.structural = {
              inner = lib.caisson.structural.mkConfiguration { };
            };
          }
          ```

          Each entry is finalized when it is forced. Its name is its
          attribute name in this option: `inner` for
          `caisson.children.structural.inner`. Its parent is this
          configuration's childless manifest. Some integrations, such as
          nixos, evaluate a configuration for each system. An entry for
          such an integration evaluates to an attribute set by system,
          with a manifest for each system:
          `config.caisson.children.nixos.laptop.x86_64-linux`. The names
          are available without finalizing anything, so
          `builtins.attrNames config.caisson.children.structural`
          evaluates no configuration.

          An entry under `lib.mkIf` whose condition is false is left
          out, as in any `attrsOf` option: it is neither a child
          configuration nor a declaration. The names of the entries
          depend on their conditions, so a condition must not depend on
          those names, or it recurses infinitely. A condition of an
          entry in `caisson.children.structural` that uses
          `caisson.children.structural` depends on them. So does a
          condition that uses `caisson.children.nixos` when a condition
          of an entry there uses `caisson.children.structural`.

          ```nix
          { config, lib, ... }:
          {
            caisson.children.structural = {
              inner = lib.caisson.structural.mkConfiguration { };
              # Left out when `withSpare` is false.
              spare = lib.mkIf config.withSpare (
                lib.caisson.structural.mkConfiguration { }
              );
            };
          }
          ```

          A child configuration, such as `inner` above, gets the result
          of this configuration's childless evaluation. That result
          leaves out `inner` and the other children. In the childless
          evaluation an entry has no result, and forcing it
          fails with a message saying so. A definition that uses an
          entry is therefore written under
          `!lib.caisson.evalManifest.childless`:

          ```nix
          # an option of this configuration, defined from its child configuration `inner`
          innerGreeting =
            if lib.caisson.evalManifest.childless then
              null
            else
              config.caisson.children.structural.inner.value.config.greeting;
          ```

          A module that only declares configurations needs no such test.
          The child configurations that it exports are added to its
          `caisson.exports` without that test.
          [`caisson.exported.<integration>`](#caissonexportedintegration)
          selects them.

          An entry that is not a configuration, or is a configuration of
          another integration, is refused. Each entry has the
          configuration type for its integration. The refusal therefore
          names the option and the file that defines the entry. It also
          names the option that takes a configuration of that
          integration. The type takes the integration from `type` in the
          entry ([`mkConfiguration`](lib-caisson.md#lib.caisson.mkConfiguration)).
          Forcing `type` evaluates nothing else of the entry. An entry that is
          a plain function of `{ name, parent }` holds no `type`, so the
          configuration type takes the integration from what calling the
          function returns. Such an entry is refused whatever systems
          are in force. It is also refused where no system is in force,
          when a
          configuration evaluated per system has no evaluation result.
          Each constructor, `lib.caisson.<integration>.mkConfiguration`,
          returns a configuration that can be declared in this option,
          called as a function of `{ name, parent }`. The nixops4,
          caisson-nixops4-composite, and caisson-nixops4-resource
          constructors are the exceptions. Each of them returns a
          deferred configuration. A deferred configuration can be
          declared in this option too, and it is finalized when its args
          are supplied. Some integrations evaluate a class that another
          integration owns. A configuration of such an integration is
          declared as a configuration of the integration that owns the
          class. For example, `lib.caisson.nixos-minimal.mkConfiguration`
          returns a nixos configuration. It is declared under
          `caisson.children.nixos` and published with the other nixos
          configurations. A configuration can declare child
          configurations of any integration.
        '';
      };
    };

  /**
    The integrations of a library that own their configurations. The
    caisson `core` module declares the children options for each of
    them.

    `integrationsOfLib lib` lists the names under `lib.caisson` whose
    value is an attribute set that contains `childrenModule`. An
    alternative integration has no `childrenModule`, since its
    configurations are declared under the integration that owns its
    class. An integration written outside caisson is among them when
    its library overlay sets `lib.caisson.<name>` to the `namespace`
    that
    [`mkIntegration`](lib-caisson-integrations.md#lib.caisson.integrations.mkIntegration)
    returns. The registries `modules`, `configs`, `libOverlays`,
    `pkgOverlays`, `evalDataDirs`, and `sourceDirs` are left out
    and not forced, because forcing `lib.caisson.configs` checks that registry
    against the library's integrations.

    # Inputs

    `lib`

    : A composed library.

    # Type

    ```
    integrationsOfLib :: Lib -> [String]
    ```
  */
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

  /**
    The module that declares `caisson.children`, `caisson.exported`,
    and `caisson.exportNote` for every integration in the library. The
    caisson `core` module imports it in every configuration evaluated
    over the library other than a package config.

    It is
    [`childrenModuleFor`](lib-caisson-integrations.md#lib.caisson.integrations.childrenModuleFor)
    applied to
    [`integrationsOfLib`](lib-caisson-integrations.md#lib.caisson.integrations.integrationsOfLib)
    of the composed library. It is a value of the library, so the
    integrations are found once for each composed library and not once
    for each evaluation. It is one module for all the integrations,
    keyed `caisson-children:<names>`, since one module costs the
    module system less than a module for each.

    # Type

    ```
    childrenModuleOfLib :: Module
    ```
  */
  childrenModuleOfLib = childrenModuleFor (integrationsOfLib final);

  /**
    The configuration classes of the integrations in the library, each
    once, such as `nixos` and `homeManager`.

    It is the `class` of each integration that
    [`integrationsOfLib`](lib-caisson-integrations.md#lib.caisson.integrations.integrationsOfLib)
    lists for the composed library. The caisson `core` module takes the
    keys for the class-keyed options under `forChildren`,
    `forNearestChildren`, and `forDirectChildren` from these classes,
    from the caisson integration classes, and from the classes other
    than `generic` with a registered module.
    `caisson.forChildren.extraDefaultModuleImports` is such an option.
    The `core` module takes the keys of `caisson.modules` from the
    classes other than `generic` with a registered module (see the
    [options reference](options.md#caissonforchildrenextradefaultmoduleimports)).

    # Type

    ```
    configurationClasses :: [String]
    ```
  */
  configurationClasses = final.lists.unique (
    builtins.concatMap (
      name:
      let
        class = final.caisson.${name}.class or null;
      in
      if builtins.isString class then [ class ] else [ ]
    ) (integrationsOfLib final)
  );

  /**
    The integrations whose configurations a configuration can declare
    as [nested configurations](../concepts/nested-configurations.md).

    `integrationsIn` takes `options` from an evaluation result. Those
    are the integrations whose `childrenModule` the configuration
    imports. That module declares `caisson.children.<integration>`,
    `caisson.exported.<integration>`, and
    `caisson.exportNote.<integration>`. `integrationsIn` returns the names
    under `caisson.children`.

    # Inputs

    `options`

    : The options of an evaluated configuration.

    # Type

    ```
    integrationsIn :: AttrSet -> [String]
    ```
  */
  integrationsIn = options: builtins.attrNames (options.caisson.children or { });

  /**
    The integrations whose `caisson.children.<integration>` some module
    in a configuration defines.

    `integrationsDeclaringIn options` lists the integrations from
    [`integrationsIn`](lib-caisson-integrations.md#lib.caisson.integrations.integrationsIn)
    whose option has a definition beside its declared default `{ }`.
    Such an option has a highest priority below 1500, the priority of
    an option default. Where a module defines the option with that
    priority, as `lib.mkOptionDefault` does, the option has more than
    one definition, the declared default among them.
    [`childrenOf`](lib-caisson-integrations.md#lib.caisson.integrations.childrenOf)
    and the export of child configurations force only those
    integrations. So caisson does not merge the options for an
    integration when the configuration declares no configurations for
    it. Forcing the option priority and the definitions merges no
    value.

    # Inputs

    `options`

    : The options of an evaluated configuration.

    # Type

    ```
    integrationsDeclaringIn :: AttrSet -> [String]
    ```
  */
  integrationsDeclaringIn =
    options:
    builtins.filter (
      name:
      let
        option = options.caisson.children.${name};
      in
      option.highestPrio < 1500 || builtins.length option.definitionsWithLocations > 1
    ) (integrationsIn options);

  /**
    The child configurations of an evaluated configuration, by
    integration and then attribute name.

    `childrenOf` takes the options and `config` from an evaluated
    configuration. It returns the values of its
    `caisson.children.<integration>` options, which finalize each
    entry when forced. It leaves out an integration with no child
    configurations. The result is the `children` that
    [`mkModuleConfiguration`](lib-caisson-integrations.md#lib.caisson.integrations.mkModuleConfiguration)
    passes to
    [`lib.caisson.mkConfiguration`](lib-caisson.md#lib.caisson.mkConfiguration).
    `childrenOf` forces only the options that some module in the
    configuration defines
    ([`integrationsDeclaringIn`](lib-caisson-integrations.md#lib.caisson.integrations.integrationsDeclaringIn)).

    # Inputs

    Takes an attribute set with these attributes:

    `options` (AttrSet; _required_)

    : The options of the evaluated configuration.

    `config` (AttrSet; _required_)

    : The `config` of the evaluated configuration.

    # Type

    ```
    childrenOf :: { options :: AttrSet; config :: AttrSet; } -> AttrSet
    ```
  */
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
  # only its declaration is forced. So the declarations are forced in
  # the childless evaluation too, and forcing them evaluates no child.
  # A child configuration gets the declarations of its siblings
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
                what = "The configuration `caisson.children.${name}.${childName}`";
                inherit parent;
              } child
            )
        ) (option.type.merge option.loc option.definitionsWithLocations);
    in
    filterAttrs (_: declared: declared != { }) (
      genAttrs (integrationsDeclaringIn options) declarationsOf
    );

  /**
    Builds a second integration over a module class that another
    integration owns, such as `caisson.nixos-minimal` over the `nixos`
    class.

    The result is the value to publish as `lib.caisson.<name>`. It
    contains the entry points from the declaration, which are pattern
    functions as for an owner, and the `class` and the `types` from
    the owner. The types in `extra.types` are added beside the owner's
    types, as for
    [`mkIntegration`](lib-caisson-integrations.md#lib.caisson.integrations.mkIntegration).
    It also contains `mkConfigurations` when `mkConfiguration` takes
    `configModule` as optional, `mkTopConfiguration` when the
    declaration gives `top`, and each other attribute of `extra`.
    `mkConfigurations` is built as `mkIntegration` builds it, keyed by
    `name`. It returns a configuration for each configuration
    registered for this integration (`lib.caisson.configs.<name>`),
    such as `configs/nixos-minimal/<name>` for `caisson.nixos-minimal`.
    The result has no `mkModule`, because modules of the class are
    registered through the owner. It has no `childrenModule`, because
    its configurations belong to the owner.

    The composition that its entry points evaluate over should build
    on the composition that the owner publishes. Then the evaluators
    cannot produce different configurations from the same arguments.
    `caisson.nixos-minimal` composes through `caisson.nixos.compose`.
    `caisson.home-manager-minimal` composes through
    `caisson.home-manager.configuration`, which builds on
    `caisson.home-manager.compose`.

    Each integration that caisson ships is declared with these
    constructors. `mkIntegration` declares the owners of a class:
    nixos, nixos-test, nix-unit, flake-parts, structural, home-manager,
    colmena, caisson-colmena, disko, caisson-disko, terranix,
    system-manager, nix-darwin, hjem, caisson-facter, caisson-microvm,
    caisson-nixops4-composite, caisson-nixops4-resource, nixops4,
    treefmt-nix, nvf, nixvim, nemacs, nix-topology, kubenix, nixidy,
    and nixpkgs. `mkAltIntegration` declares `caisson.nixos-minimal`,
    `caisson.microvm`, and `caisson.home-manager-minimal`.
    `caisson.nixos-minimal` and `caisson.microvm` evaluate the class
    that nixos owns, and `caisson.home-manager-minimal` the class that
    home-manager owns. Each overlay file contains the composition, the
    evaluator step, the patterns, and the extras for its integration,
    and nothing else.

    # Inputs

    Takes an attribute set with these attributes:

    `name` (String; _required_)

    : This integration's name, such as `"nixos-minimal"`. It is the
      integration's key under `lib.caisson`, and the registry of
      configurations lists its configurations under it.

    `over` (AttrSet; _required_)

    : The integration that owns the class, taken from the lib, such
      as `final.caisson.nixos`.

    `mkConfiguration` (AttrSet -> a; _required_)

    : The entry point, a pattern function.

    `mkConfigurationWithEcosystemArgs` (AttrSet -> a; _required_)

    : The entry point with the same pattern plus `ecosystemArgs`.

    `top` (Null | (AttrSet -> b); default `null`)

    : As for `mkIntegration`.

    `extra` (AttrSet; default `{ }`)

    : Further members of the namespace.

    # Type

    ```
    mkAltIntegration ::
      {
        name :: String;
        over :: AttrSet;
        mkConfiguration :: AttrSet -> a;
        mkConfigurationWithEcosystemArgs :: AttrSet -> a;
        top? :: Null | (AttrSet -> b);
        extra? :: AttrSet;
      }
      -> AttrSet
    ```
  */
  mkAltIntegration =
    {
      name,
      over,
      mkConfiguration,
      mkConfigurationWithEcosystemArgs,
      top ? null,
      extra ? { },
    }:
    if !(builtins.isAttrs over && over ? mkModule) then
      throw "caisson.integrations.mkAltIntegration: `over` of the integration `${name}` is ${
        if builtins.isAttrs over then
          "an attribute set without `mkModule`"
        else if builtins.isInt over then
          "an int"
        else
          "a ${builtins.typeOf over}"
      }, and it must be the integration that owns the class, such as `final.caisson.nixos`."
    else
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
