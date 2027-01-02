# SPDX-License-Identifier: MIT
#
# The selection of registered modules: entries by name, the framework
# module of a class, the config module of a configuration, the keys of
# registered modules, and the selections that `moduleImports` and the
# configurations above make.
{
  final,
  closure-lib,
  h,
}:
let
  inherit (h)
    appliedSelection
    classOfModule
    defaultSelectionOf
    excludedSelectionOf
    inSource
    inlineModuleFile
    innerKeyOf
    isRefusalModule
    keptDefaultSelectionOf
    named
    positionOf
    raiseRefusal
    readerKeyOf
    refusalModule
    refusalModuleRaising
    registryKeyOf
    registryPartsOf
    select
    selectedModulesOf
    shapedSelection
    showDefinitionFile
    showNamePath
    showPath
    tagArgumentRefusalOf
    tagArgumentRefusalsOf
    ;
in
{
  /**
    Whether a registry name refers to an entry in this library.

    `named leaf name` is true when `name` is `leaf`, the entry the
    library registers, or `<project>/<leaf>`, the entry of a project
    that the library lists directly in `projects`. These are the keys
    that [`namedKeys`](lib-caisson.md#lib.caisson.namedKeys) gives over
    the library's manifest, by the rule that the lib overlay selection
    follows. An entry that a listed project re-exports from a project
    it lists, such as `a/b/core`, is not named.

    # Inputs

    `leaf`

    : The entry name, such as `"core"`.

    `name`

    : The registry name to test.

    # Type

    ```
    named :: String -> String -> Bool
    ```

    # Examples

    In a library that lists `caisson` and `a`:

    ```nix
    named "core" "caisson/core"
    => true
    named "core" "hardcore"
    => false
    named "core" "a/b/core"
    => false
    ```
  */
  named =
    leaf:
    let
      manifest = final.caisson-core.libManifest or null;
      keys = final.caisson-core.namedKeys (if manifest == null then { } else manifest) leaf;
    in
    name: builtins.elem name keys;

  /**
    The entries of a registry whose names refer to an entry, in name
    order.

    `select leaf registry` returns the entries of `registry` whose
    names refer to `leaf`, as
    [`named`](lib-caisson-integrations.md#lib.caisson.integrations.named)
    decides it.
    [`coreModules`](lib-caisson-integrations.md#lib.caisson.integrations.coreModules)
    is `select "core"`, and
    [`defaultModuleImports`](lib-caisson-integrations.md#lib.caisson.integrations.defaultModuleImports)
    is `select "default"`.

    # Inputs

    `leaf`

    : The entry name, such as `"core"`.

    `registry`

    : An attribute set of entries by name, such as this library's class
      registry `lib.caisson.modules.<class>`.

    # Type

    ```
    select :: String -> AttrSet -> [a]
    ```

    # Examples

    In a library that registers a NixOS module `core` and lists
    `caisson`:

    ```nix
    select "core" lib.caisson.modules.nixos
    => [
      lib.caisson.modules.nixos."caisson/core"
      lib.caisson.modules.nixos.core
    ]
    ```
  */
  select =
    leaf: registry:
    builtins.map (name: registry.${name}) (builtins.filter (named leaf) (builtins.attrNames registry));

  /**
    The framework module of a class, which each evaluation of the
    class imports.

    `frameworkModules class registry` returns the caisson core module
    for the class, taken from the caisson closure, followed by
    [`coreModules`](lib-caisson-integrations.md#lib.caisson.integrations.coreModules)
    applied to the registry. The core module is taken from the closure,
    so it is included however the integration was registered. It declares
    `caisson.manifest`, `caisson.children.<integration>`,
    `caisson.exported.<integration>`,
    `caisson.exportNote.<integration>`, and `caisson.exports`. A class
    that caisson registers no `core` for, such as the class of an
    integration that a project adds to `lib.caisson`, gets the
    `generic` modules `caisson` and `top-level-checks`, as the `nixos`
    class's `core` imports them.

    Structural, flake-parts, nixos, and nixos-minimal configurations
    are built with `frameworkModules` and
    [`mkModuleConfiguration`](lib-caisson-integrations.md#lib.caisson.integrations.mkModuleConfiguration).

    # Inputs

    `class`

    : The module class, such as `"nixos"`.

    `registry`

    : The class's registry in the composition that the evaluation runs
      in, such as `lib.caisson.modules.nixos`.

    # Type

    ```
    frameworkModules :: String -> AttrsOf Module -> [Module]
    ```

    # Examples

    In a library that registers a `nixos` module `core` and lists
    `caisson`:

    ```nix
    frameworkModules "nixos" lib.caisson.modules.nixos
    => [
      {
        key = "caisson.nixos";
        imports = [ closure-lib.caisson.modules.nixos.core ];
      }
      lib.caisson.modules.nixos."caisson/core"
      lib.caisson.modules.nixos.core
    ]
    ```
  */
  frameworkModules =
    class: registry:
    [
      {
        key = "caisson.${class}";
        imports = [
          (closure-lib.caisson.modules.${class}.core or {
            imports = [
              closure-lib.caisson.modules.generic.caisson
              closure-lib.caisson.modules.generic.top-level-checks
            ];
          }
          )
        ];
      }
    ]
    ++ select "core" registry;

  /**
    A configuration's module, taken from the configuration registry
    when the configuration is given none.

    `configModuleOf` gives the module for the `integration`
    configuration `name`, taken from `lib`. It returns a `configModule`
    that is given as it was given, except an inline module: a
    function, or an attribute set with no `_file` and no `key`. An
    inline module gets a `_file` that names it as the configuration's inline module, with
    its path
    ([`inlineModuleFile`](lib-caisson-integrations.md#lib.caisson.integrations.inlineModuleFile)),
    so the errors that the module system raises about its definitions
    name it.

    Without `configModule`, the function returns the configuration
    registered under `name` in `lib.caisson.configs.<integration>`. A
    nixos-minimal configuration named `small` takes
    `configs/nixos-minimal/small` and never `configs/nixos/small`.
    With `optional`, a configuration with nothing registered under its
    name has no config module, and the function returns null. The
    structural integration passes `optional` for a nested
    configuration, and for a top configuration with nothing registered for
    the integration. The nixpkgs package config `default` passes it
    too. A configuration declared with no config module passes
    `configModule = { };`.

    A top configuration whose `mkLib` call passes no `name` has no name.
    With nothing registered for its integration, as in a project that
    only registers modules, it has no config module, and the function
    returns null.

    Without `configModule`, `configModuleOf` refuses these with a
    [`refusalModule`](lib-caisson-integrations.md#lib.caisson.integrations.refusalModule):

    - A configuration whose registered file is the file that a
      configuration above it took by the same name. A configuration's
      file is not available to the configurations nested in
      it, so that a file that declares a configuration of its
      integration under its name does not nest without end. Two files
      that declare each other's configurations are refused the same
      way. This refusal applies with `optional` too, and the message
      names the configuration above.
    - A top configuration with no name, where something is registered for
      the integration and `optional` is not set. The message lists the
      registered configurations.
    - A configuration with nothing registered under its name, where
      `optional` is not set. The message lists the registered
      configurations. When a registry group that names no
      integration contains an entry under that name, the refusal is the
      error that forcing the entry raises, which says where the entry
      belongs.

    A configuration given `configModule` is not checked, and the file
    stays registered for everything else that uses the registry. Each
    registry entry is keyed `configs.<integration>.<name>@<project>`,
    so a registered module's `declaration` event names its entry,
    whether `configModuleOf` took it or the configuration gave it
    ([`declarationEventsOf`](lib-caisson-integrations.md#lib.caisson.integrations.declarationEventsOf)).

    # Inputs

    Takes an attribute set with these attributes:

    `lib` (Lib; _required_)

    : The library that the configuration is evaluated over.

    `integration` (String; _required_)

    : The integration, which names the `lib.caisson.configs` group to
      take the module from, such as `"nixos"`.

    `name` (Null | String; _required_)

    : The configuration name, or null for a top configuration whose `mkLib`
      call passes no `name`.

    `configModule` (Null | Module; default `null`)

    : The module the configuration is given.

    `optional` (Bool; default `false`)

    : Whether a configuration with nothing registered under its name
      has no config module, in place of a refusal.

    # Type

    ```
    configModuleOf ::
      {
        lib :: Lib;
        integration :: String;
        name :: Null | String;
        configModule? :: Null | Module;
        optional? :: Bool;
      }
      -> Null | Module
    ```
  */
  configModuleOf =
    {
      lib,
      integration,
      name,
      configModule ? null,
      optional ? false,
    }:
    let
      configs = lib.caisson.configs or { };
      registered = configs.${integration} or { };
      names = builtins.attrNames registered;
      # The configuration above this one that took the file
      # registered under `name` by its name, null for none. The
      # configurations above are the `ancestors` of the evaluation
      # manifest, each with the `configGroup` it took its file from
      # by its name (`mkModuleConfiguration`).
      manifest = lib.caisson-core.evalManifest or null;
      takenAbove =
        if manifest == null then
          null
        else
          final.findFirst (
            above: (above.name or null) == name && (above.configGroup or null) == integration
          ) null (manifest.ancestors or [ ]);
      # The groups of the registry that name no integration and hold
      # an entry under the name of the configuration. Reading such
      # an entry raises the error that says where it belongs.
      misplaced = builtins.filter (
        group:
        let
          value = (lib.caisson or { }).${group} or null;
        in
        !(builtins.isAttrs value && value ? class && value ? mkConfiguration) && configs.${group} ? ${name}
      ) (builtins.attrNames configs);
      # Whether a module given is inline: a function, or an attribute
      # set with no `_file` and no `key`. A file, and a module from
      # the registry, which carries its key, keep the file they
      # have.
      isInline =
        module:
        !(builtins.isPath module || builtins.isString module)
        && !(builtins.isAttrs module && (module ? _file || module ? key));
      # An inline module with the `_file` `file`, where the module
      # has none. The module stays where it was given, so its
      # definitions merge in the order of the modules beside it: an
      # attribute set gains the attribute, and a function is imported
      # by a module that carries the file. The module system gives an
      # imported module the `_file` of the module that imports it, so
      # the definitions of the function keep that file, and the
      # declaration event takes the file of the wrapper. A function
      # that returns anything other than a module is refused by the
      # module system, as it refuses any module that does not look
      # like a module.
      withFileOnSet =
        file: module:
        if builtins.isAttrs module && !(module ? _file) then module // { _file = file; } else module;
      withFile =
        file: module:
        if final.isFunction module then
          {
            _file = file;
            imports = [ module ];
          }
        else
          withFileOnSet file module;
    in
    if configModule != null then
      if manifest != null && isInline configModule then
        withFile (inlineModuleFile manifest) configModule
      else
        configModule
    else if name == null then
      if optional || names == [ ] then
        null
      else
        refusalModule ''
          caisson: the ${integration} top configuration has no name, since the mkLib call
          passes no `name`, and it is given no `configModule`. The configurations
          registered for ${integration} are ${builtins.concatStringsSep ", " names}.
          Set `name` in the mkLib call to the name of the configuration registered
          as the top configuration, pass the module as `configModule`, or pass
          `configModule = { };` to declare the top configuration with no config module.
        ''
    else if registered ? ${name} then
      if takenAbove == null then
        registered.${name}
      else
        refusalModule ''
          caisson: the ${integration} configuration `${name}` at ${showNamePath (final.caisson-core.namePathOf manifest)}
          is given no `configModule`, and the configuration registered under its name,
          at configs/${integration}/${name}, is the file of the ${takenAbove.type} configuration `${name}`
          it is nested in, ${
            if final.caisson-core.namePathOf takenAbove == [ ] then
              "the top configuration"
            else
              "at ${showNamePath (final.caisson-core.namePathOf takenAbove)}"
          }. The file of a configuration is not
          available to the configurations nested inside it, so that a configuration
          does not nest itself without end.
          Declare the nested configuration under another name, or pass its module as `configModule`.
        ''
    else if optional then
      null
    else if misplaced != [ ] then
      refusalModuleRaising configs.${builtins.head misplaced}.${name}
    else
      refusalModule ''
        caisson: the ${integration} configuration `${name}` is given no `configModule`, and
        no configuration is registered under its name, at configs/${integration}/${name}.
        The configurations registered for ${integration} are ${
          if names == [ ] then "none" else builtins.concatStringsSep ", " names
        }.
        Register the configuration under its name, pass the module as `configModule`, or
        pass `configModule = { };` to declare the configuration with no config module.
      '';

  /**
    A module that an integration adds to a configuration's modules,
    wrapped with a key and a file.

    `caissonModule { key, file, module }` is a module with the key
    `key` and the file `file` that imports `module`. An integration
    wraps each module it adds to a configuration's modules this way,
    with a key of the form `caisson.<class>.<purpose>` and a file of
    the form `caisson-<class>:<purpose>`. The `declaration` event
    then names the file even where `module` is a function, and the key
    names the module in the evaluation's history.

    # Inputs

    Takes an attribute set with these attributes:

    `key` (String; _required_)

    : The module key, such as `"caisson.treefmt.pkgSet"`.

    `file` (String; _required_)

    : The module file, such as `"caisson-treefmt:pkgs"`.

    `module` (Module; _required_)

    : The module to wrap.

    # Type

    ```
    caissonModule ::
      {
        key :: String;
        file :: String;
        module :: Module;
      }
      -> Module
    ```

    # Examples

    The treefmt-nix integration adds its package set this way:

    ```nix
    caissonModule {
      key = "caisson.treefmt.pkgSet";
      file = "caisson-treefmt:pkgs";
      module = {
        inherit pkgs;
      };
    }
    => {
      key = "caisson.treefmt.pkgSet";
      _file = "caisson-treefmt:pkgs";
      imports = [ { inherit pkgs; } ];
    }
    ```
  */
  caissonModule =
    {
      key,
      file,
      module,
    }:
    {
      inherit key;
      _file = file;
      imports = [ module ];
    };

  /**
    A module with the class of each module in it checked, as the module
    system checks it for an evaluation of a class, for an integration
    whose evaluator evaluates its modules without a class.

    `classCheckedModule { context, class } module` is `module` with
    each module that states a class other than `class`
    ([`classOfModule`](lib-caisson-integrations.md#lib.caisson.integrations.classOfModule))
    replaced by a
    [`refusalModule`](lib-caisson-integrations.md#lib.caisson.integrations.refusalModule)
    with the message ``<context>: the module `<file>` (class: "<stated>")
    cannot be imported into a configuration of the class "<class>".``
    A function is wrapped in a function with its argument pattern,
    which the evaluation calls with the arguments it calls any module
    with, and the module it returns is checked. A path is imported and
    checked, with the path as its key and file, the key the module
    system gives it. The modules that a module imports are checked the
    same way. The terranix and nixidy integrations check their modules
    this way, since terranix's core and nixidy's `mkEnv` evaluate the
    modules without a class.

    # Inputs

    Takes an attribute set with these attributes:

    `context` (String; _required_)

    : The prefix of the refusal, such as `"caisson.terranix"`.

    `class` (String; _required_)

    : The class of the evaluation, such as `"terranix"`.

    Then the module to check.

    # Type

    ```
    classCheckedModule ::
      {
        context :: String;
        class :: String;
      }
      -> Module
      -> Module
    ```

    # Examples

    ```nix
    classCheckedModule {
      context = "caisson.terranix";
      class = "terranix";
    } {
      _file = "probe.nix";
      imports = [ { _class = "nixos"; } ];
    }
    => {
      _file = "probe.nix";
      imports = [
        (refusalModule ''
          caisson.terranix: the module `probe.nix` (class: "nixos")
          cannot be imported into a configuration of the class "terranix".
        '')
      ];
    }
    ```
  */
  classCheckedModule =
    { context, class }:
    let
      checkedIn =
        file: module:
        if final.isFunction module then
          final.caisson-core.functions.setFunctionArgs (args: checkedIn file (module args)) (
            final.caisson-core.functions.functionArgs module
          )
        else if builtins.isPath module || builtins.isString module then
          let
            path = toString module;
            # The module the path holds, keyed and named by the path, as
            # the module system keys it, unless it sets a `key` or a
            # `_file`. A refusal keeps the key `caisson.refusal`, so
            # disabling the path does not remove it.
            keyed =
              checked:
              {
                _file = path;
                key = path;
              }
              // checked;
            checked = checkedIn path (import module);
          in
          if final.isFunction checked then
            final.caisson-core.functions.setFunctionArgs (args: keyed (checked args)) (
              final.caisson-core.functions.functionArgs checked
            )
          else
            keyed checked
        else if builtins.isAttrs module && (module._type or "module") == "module" then
          let
            here = module._file or file;
            stated = classOfModule module;
          in
          if stated == null || stated == class then
            module
            // (if module ? imports then { imports = builtins.map (checkedIn here) module.imports; } else { })
          else
            refusalModule ''
              ${context}: the module `${here}` (class: "${stated}")
              cannot be imported into a configuration of the class "${class}".
            ''
        else
          module;
    in
    checkedIn "<unknown-file>";

  # The parts of the key of a module of the registry,
  # `modules.<class>.<name>@<project>`: the registry key and the
  # project that registered the module, null where the library
  # names no project. The project is what follows the last `@`, so
  # a registry name may hold an `@` of its own.
  registryPartsOf =
    key:
    let
      parts = final.splitString "@" key;
      registered = final.last parts;
      split = builtins.length parts >= 2;
    in
    {
      key = if split then builtins.concatStringsSep "@" (final.init parts) else key;
      project = if !split || registered == "" then null else registered;
    };

  # The registry key of a module of the registry, null for any
  # other module.
  registryKeyOf =
    module:
    if builtins.isAttrs module && final.hasPrefix "modules." (module.key or "") then
      (registryPartsOf module.key).key
    else
      null;

  # The key of the module that a registered module wraps,
  # `registered.modules.<class>.<name>@<project>` (`keyedModules`),
  # null where it wraps none. `module` is a module of the registry
  # or a node of an import graph, which holds the modules it
  # imports in the same place.
  innerKeyOf =
    module:
    let
      imported = if builtins.isAttrs module then module.imports or [ ] else [ ];
      first = if imported == [ ] then null else builtins.head imported;
      key = if builtins.isAttrs first then first.key or null else null;
    in
    if builtins.isString key && final.hasPrefix "registered.modules." key then key else null;

  # The key of a registered module in the registry of the library
  # `lib`, the library of the configuration whose record names the
  # module, null for a module that is not from a registry. `module`
  # is a module of a registry or a node of an import graph. The key
  # it carries, `modules.<class>.<name>@<project>`, names it as the
  # registry it was taken from names it. The key of the module it
  # wraps names it as the registry of the project that registered
  # it names it, whichever registry it was taken from
  # (`innerKeyOf`).
  #
  # A module taken from another registry carries the key of that
  # registry: the NixOS module `default` of caisson adds
  # `nixos-parent` from the library of caisson, where it has no
  # prefix. The result is the key of the entry of `lib` that wraps
  # the same module, `modules.homeManager.caisson/nixos-parent` in a
  # library that lists caisson as `caisson`. So a key with no prefix
  # names an entry that the library registers itself.
  #
  # A module that no entry of `lib` wraps is keyed by the key of the
  # module it wraps, `registered.modules.<class>.<name>@<project>`,
  # with its name in the registry of the project that registered it,
  # as `registered.modules.homeManager.extra@elsewhere`. A key of an
  # entry of `lib` starts with `modules.`, whatever the name of the
  # entry holds, so this key names no entry of `lib`. A project name
  # holds no `@`, so the project is what follows the last `@`.
  #
  # Applied to `lib` alone, it indexes the registry of `lib` once
  # for every module it is then applied to.
  readerKeyOf =
    lib:
    let
      registries = lib.caisson.modules or { };
      # The number of `/` in a registry name: 0 for an entry `lib`
      # registers itself, 1 for an entry of a project it lists, and
      # more for an entry that such a project re-exports.
      depthOf = name: builtins.length (builtins.filter builtins.isList (builtins.split "/" name));
      # By class, the name of each entry of `lib` by the inner key
      # of the module it wraps. Entries that wrap the same module
      # share an inner key: an entry of a listed project and the
      # same entry re-exported by another listed project. The name
      # with the fewest `/` names the module, and of names with as
      # many, the first in order.
      namesByInnerKey = builtins.mapAttrs (
        _class: registry:
        builtins.listToAttrs (
          builtins.sort (a: b: depthOf a.value < depthOf b.value) (
            builtins.concatMap (
              name:
              let
                inner = innerKeyOf registry.${name};
              in
              if inner == null then
                [ ]
              else
                [
                  {
                    name = inner;
                    value = name;
                  }
                ]
            ) (builtins.attrNames registry)
          )
        )
      ) registries;
    in
    module:
    let
      key = builtins.unsafeDiscardStringContext (toString module.key);
      parts = registryPartsOf key;
      matched = builtins.match "modules\\.([^.]+)\\.(.*)" parts.key;
      class = builtins.head matched;
      name = builtins.elemAt matched 1;
      inner = innerKeyOf module;
      names = namesByInnerKey.${class} or { };
    in
    if registryKeyOf module == null then
      null
    else if matched == null then
      parts.key
    else if ((registries.${class} or { }).${name}.key or null) == key then
      parts.key
    else if inner == null then
      parts.key
    else if names ? ${inner} then
      "modules.${class}.${names.${inner}}"
    else
      inner;

  # A selection of modules of `class` applied to `lib`, the lib of
  # the configuration it selects for, with its shape checked. A
  # selection is a function of that lib that returns a list of
  # registered modules. `name` is the argument or the option that
  # gives the selection, and `context` names where it is given, for
  # the message of a selection that is not a function or returns no
  # list. A selection that is not a function or returns no list
  # selects a `refusalModule` alone, so the configuration is
  # evaluated without it and its outputs alone fail. The modules of
  # a selection of the right shape are returned as they are.
  shapedSelection =
    {
      context,
      name,
      class,
    }:
    lib: selection:
    let
      shape = "`${name} = lib: [ lib.caisson.modules.${class}.<name> ];`";
      selected = selection lib;
    in
    if !final.isFunction selection then
      [
        (refusalModule ''
          ${context}: `${name}` is a function that receives the lib of the
          configuration and returns a list of registered modules, ${shape},
          but got ${if builtins.isInt selection then "an" else "a"} ${builtins.typeOf selection}.
        '')
      ]
    else if !builtins.isList selected then
      [
        (refusalModule ''
          ${context}: `${name}` is a function that receives the lib of the
          configuration and returns a list of registered modules, ${shape},
          but it returned ${if builtins.isInt selected then "an" else "a"} ${builtins.typeOf selected}.
        '')
      ]
    else
      selected;

  # A selection or an addition of modules of `class` applied to
  # `lib`, the lib of the configuration it selects for, with its
  # shape checked (`shapedSelection`, whose arguments it takes) and
  # the class of each module checked.
  #
  # Guard: in a selection or an addition, a module of the registry
  # whose class (`classOfModule`) is not `class` is refused with its
  # registry key and its class. The selection holds a
  # `refusalModule` in its place, so the configuration is evaluated
  # without it and the outputs of the configuration alone fail. A
  # module of the class generic states no class, so any selection
  # takes it. A module that is not from the registry is taken as it
  # is.
  appliedSelection =
    {
      context,
      name,
      class,
    }:
    lib: selection:
    let
      checked =
        module:
        let
          key = registryKeyOf module;
          stated = if key == null then null else classOfModule module;
        in
        if stated == null || stated == class then
          module
        else
          refusalModule ''
            ${context}: `${name}` selects the registered module `${key}`,
            a module of the class `${stated}`, and the selection takes modules of the class `${class}`.
          '';
    in
    builtins.map checked (shapedSelection { inherit context name class; } lib selection);

  # The default selection of `class` for a configuration, by the
  # rule of `moduleImportsOf`, as `{ module; entry; }` pairs: each
  # entry of `registry` named `default`, with a null `entry`, then
  # each module the levels above added, with the addition that
  # added it (`{ select; level; file; }`, marked `nearest` or
  # `direct` where it came from `caisson.forNearestChildren` or
  # `caisson.forDirectChildren`).
  #
  # Guard: a default holds registry entries alone, so every module
  # in it has a key and an origin. A module with no registry key, an
  # inline module, is refused with the level and the file that added
  # it: a `refusalModule` stands in its place, so the configuration
  # is evaluated without it and its outputs alone fail, whatever the
  # act.
  defaultSelectionOf =
    class:
    { lib, manifest }:
    registry:
    let
      containerOf =
        entry:
        if entry.nearest or false then
          "caisson.forNearestChildren"
        else if entry.direct or false then
          "caisson.forDirectChildren"
        else
          "caisson.forChildren";
      levelOf =
        entry:
        if (entry.level or [ ]) == [ ] then
          "the top configuration"
        else
          "the configuration `${showPath entry.level}`";
      fileOf =
        entry:
        if (entry.file or null) == null then
          "a file caisson has no record of"
        else
          showDefinitionFile entry.file;
      checked =
        what: pair:
        if isRefusalModule pair.module then
          pair
        else if registryKeyOf pair.module == null then
          pair
          // {
            module = refusalModule ''
              The default selection of the ${class} class holds a module with no registry key,
              ${what}. A default selection holds registry entries alone, so that every
              module in it has a key and an origin. Register the module, in the
              `modules` field of the mkLib call or in a project the mkLib call lists,
              and add it by reference, as `lib.caisson.modules.${class}.<name>`.
            '';
          }
        else
          pair;
    in
    builtins.map (
      name:
      checked "the registry entry `${name}`" {
        module = registry.${name};
        entry = null;
      }
    ) (builtins.filter (named "default") (builtins.attrNames registry))
    ++ builtins.concatMap (
      entry:
      builtins.map
        (
          module:
          checked
            "added by ${levelOf entry} through `${containerOf entry}.extraDefaultModuleImports.${class}` in ${fileOf entry}"
            {
              inherit module entry;
            }
        )
        (
          appliedSelection {
            context = "${levelOf entry}, in ${fileOf entry}";
            name = "${containerOf entry}.extraDefaultModuleImports.${class}";
            inherit class;
          } lib entry.select
        )
    ) (manifest.defaultModuleImports.${class} or [ ]);

  # The exclusions from the default selection of `class` for a
  # configuration constructed with `args`, as `{ module; entry; }`
  # pairs: each module the levels above excluded for the class
  # (`excludedDefaultModuleImports` of `caisson.forChildren`,
  # `caisson.forNearestChildren`, and `caisson.forDirectChildren`),
  # with the record that excluded it, marked `nearest` or `direct` as
  # an addition is (`defaultSelectionOf`), then each module that the
  # configuration's `excludedDefaultModuleImports` argument selects,
  # with a null `entry`. Each selection is applied to `lib`, the
  # configuration's lib.
  #
  # Guard: an exclusion is matched by registry key, so a module with
  # no registry key, an inline module, is refused, and the message
  # names where it was given. A `refusalModule` stands in its place, and the
  # configuration imports it, so its outputs alone fail, whatever the
  # act. A module registered in another class matches no entry of
  # the default, so it excludes nothing.
  excludedSelectionOf =
    class:
    { lib, manifest }:
    args:
    let
      given = args.excludedDefaultModuleImports or null;
      # The configuration, as the refusals name it. A package config
      # gives the manifest of the lib with the type `nixpkgs` and the
      # name of the package config, so it is named as a package config.
      configurationText =
        let
          named = if manifest ? name then " `${toString manifest.name}`" else "";
        in
        if manifest.type == "nixpkgs" then
          "the package config${named}"
        else
          "the ${manifest.type} ${
            if final.caisson.integrations.isCaissonTop manifest then "top " else ""
          }configuration${named}";
      position = builtins.unsafeGetAttrPos "excludedDefaultModuleImports" args;
      where =
        if position == null then
          ""
        else
          ", in `${inSource position.file}` at line number ${toString position.line}";
      containerOf =
        entry:
        if entry.nearest or false then
          "caisson.forNearestChildren"
        else if entry.direct or false then
          "caisson.forDirectChildren"
        else
          "caisson.forChildren";
      levelOf =
        entry:
        if (entry.level or [ ]) == [ ] then
          "the top configuration"
        else
          "the configuration `${showPath entry.level}`";
      fileOf =
        entry:
        if (entry.file or null) == null then
          "a file caisson has no record of"
        else
          showDefinitionFile entry.file;
      checked =
        what: pair:
        if isRefusalModule pair.module || registryKeyOf pair.module != null then
          pair
        else
          pair
          // {
            module = refusalModule ''
              The exclusions from the default selection of the ${class} class hold a module with no
              registry key, ${what}. An exclusion is matched by registry key, so it names
              registry entries alone, as `lib.caisson.modules.${class}.<name>`.
            '';
          };
    in
    builtins.concatMap (
      entry:
      builtins.map
        (
          module:
          checked
            "excluded by ${levelOf entry} through `${containerOf entry}.excludedDefaultModuleImports.${class}` in ${fileOf entry}"
            {
              inherit module entry;
            }
        )
        (
          shapedSelection {
            context = "${levelOf entry}, in ${fileOf entry}";
            name = "${containerOf entry}.excludedDefaultModuleImports.${class}";
            inherit class;
          } lib entry.select
        )
    ) (manifest.excludedDefaultModuleImports.${class} or [ ])
    ++ (
      if given == null then
        [ ]
      else
        builtins.map
          (
            module:
            checked "given in `excludedDefaultModuleImports`${where}" {
              inherit module;
              entry = null;
            }
          )
          (
            shapedSelection {
              context = "${configurationText}${where}";
              name = "excludedDefaultModuleImports";
              inherit class;
            } lib given
          )
    );

  # The default selection of `class` for a configuration constructed
  # with `args`, with its exclusions applied: `kept`, the pairs of
  # `defaultSelectionOf` whose module no exclusion
  # (`excludedSelectionOf`) matches by registry key, keyed as the
  # registry of `lib` keys it (`readerKeyOf`), then the refusal of
  # each exclusion that is refused; and `excluded`, the pairs of
  # `excludedSelectionOf` that are refused or that match a keyed
  # entry of the default selection, in their order. A refused pair
  # stays in `excluded`, so it fails where it is forced. A module that
  # the default selection does not hold excludes nothing, and is not
  # in `excluded`. A refused module of the default selection is kept,
  # so it fails the configuration's outputs.
  keptDefaultSelectionOf =
    class:
    { lib, manifest }:
    args: registry:
    let
      keyOf = readerKeyOf lib;
      exclusions = excludedSelectionOf class { inherit lib manifest; } args;
      refused = builtins.filter (pair: isRefusalModule pair.module) exclusions;
      excludedKeys = builtins.map (pair: keyOf pair.module) (
        builtins.filter (pair: !(isRefusalModule pair.module)) exclusions
      );
      default = defaultSelectionOf class { inherit lib manifest; } registry;
      keyed = pair: !(isRefusalModule pair.module) && registryKeyOf pair.module != null;
      defaultKeys = builtins.map (pair: keyOf pair.module) (builtins.filter keyed default);
      kept = builtins.filter (
        pair: !(keyed pair) || !(builtins.elem (keyOf pair.module) excludedKeys)
      ) default;
    in
    {
      kept = kept ++ refused;
      excluded = builtins.filter (
        pair: isRefusalModule pair.module || builtins.elem (keyOf pair.module) defaultKeys
      ) exclusions;
    };

  # The default comes from `keptDefaultSelectionOf`, the selected
  # modules from `selectedModulesOf`, and each key from
  # `readerKeyOf`, whichever library the module was taken from.
  /**
    The record of how a configuration selected its modules, which
    `topside selection show` prints.

    `selectionAccountOf selection given` says how a configuration of
    `selection.class`, constructed with `selection.args`, selected its
    modules. Each configuration manifest records it as
    `moduleImports`, through the
    [`mkModuleConfiguration`](lib-caisson-integrations.md#lib.caisson.integrations.mkModuleConfiguration)
    argument `selection`. The record has these attributes:

    - `act` is `default` when the configuration took its class
      default, `appended` when it gave `extraModuleImports` alone, and
      `reset` when it gave `moduleImports`.
    - `position` is the project, the file, and the line number where
      the configuration gave the argument, and null for `default`. A
      position has the shape that
      [`recordOf`](lib-caisson-integrations.md#lib.caisson.integrations.recordOf)
      describes.
    - `default` is the default that applies, whatever the act. It
      lists the registry entries named `default`, with a null `level`,
      `file`, and `project`. Then it lists each entry that a
      configuration above added through
      `caisson.forChildren.extraDefaultModuleImports` for every
      configuration of the class nested in it. Each of these entries
      has the name path to that configuration, the file that defines
      the entry, and the project whose source contains that file, or
      null where no source contains it. Next, it lists each entry that a
      configuration above added through
      `caisson.forNearestChildren.extraDefaultModuleImports` for the
      nearest configurations of the class, when this configuration is
      one of them. Each of these entries has the name path, the file,
      and the project as well, and `nearest = true`. Last, it lists
      each entry that the parent added through
      `caisson.forDirectChildren.extraDefaultModuleImports` for its
      direct children of the class. Where the parent is a structural
      configuration, the configurations above it add such entries too,
      up to and including the first that is not structural, or up to
      the top configuration. Their entries come before the parent's entries,
      with the entries of the configuration furthest up first. Each of
      these entries has the name path, the file, and the project as
      well, and `direct = true`. Only the entries from
      `caisson.forNearestChildren` have `nearest`. Only the entries
      from `caisson.forDirectChildren` have `direct`. The entries that
      an exclusion removed are not in `default`. An entry for a refused
      module of the default, such as an inline module, keeps its place,
      and forcing its `key` fails with the refusal. An entry for each
      refused exclusion follows the entries of the default, and forcing
      its `key` fails with that refusal.
    - `excluded` lists the entries that an exclusion removed from the
      default, in the shape of the entries of `default`. Like
      `default`, it is recorded whatever the act. An exclusion that
      matches no entry of the default is not listed. An entry is
      listed once, with the `level`, `file`, and `project` of the
      first exclusion that removed it. The exclusions of the
      configurations above come first, and those of the configuration
      itself last. An exclusion of the configuration itself has a null
      `level`, `file`, and `project`. An exclusion of a module with no
      registry key keeps its place in the list, and forcing its `key`
      fails with the refusal. Forcing any other entry succeeds.
    - `selected` lists the registry keys of the selected modules, and
      null for a module that is not from the registry. A refused
      module, such as a module of another class, keeps its place, and
      forcing its key fails with the refusal. A refused tag argument
      selects no module, so it does not fail this list.

    The configuration with the record has a library, and a key names
    the module in that library's registry. A key with no project
    prefix names a module that this library registers itself. The
    NixOS module `default` from caisson adds `nixos-parent` from the
    caisson library. A library that lists caisson as `caisson` records
    that module as `modules.homeManager.caisson/nixos-parent`. `file`
    is the directory containing the NixOS module that adds it,
    relative to its source root. `project` is `caisson`, the project
    whose source contains that directory.

    When the library registry has no entry for a module, the record
    names it as `registered.modules.<class>.<name>@<project>`.
    `<name>` is the module name in the registry of the project that
    registered it, and `<project>` names that project. A registry key
    starts with `modules.`, so this key names no registry entry. The
    library has no such entry when it does not list the project that
    registered the module, or when the project does not export the
    module.

    # Inputs

    `selection`

    : The `selection` argument of `mkModuleConfiguration`, with these
      attributes:

      `class` (String; _required_)

      : The class of the configuration.

      `args` (AttrSet; _required_)

      : The arguments that the configuration was constructed with.

    `given`

    : The `{ lib, manifest }` for the current evaluation.

    # Type

    ```
    selectionAccountOf ::
      { class :: String; args :: AttrSet; ... }
      -> { lib :: Lib; manifest :: Manifest; }
      -> Account

    Account :: {
      act :: "default" | "appended" | "reset";
      position :: Null | { project :: Null | String; file :: String;
                           line :: Null | Int; };
      default :: [Entry];
      excluded :: [Entry];
      selected :: [Null | String];
    }

    Entry :: {
      key :: Null | String;
      level :: Null | [{ type :: String; name :: String; }];
      file :: Null | String;
      project :: Null | String;
      nearest? :: Bool;
      direct? :: Bool;
    }
    ```

    # Examples

    A home-manager configuration nested in the NixOS configuration
    `laptop` records:

    ```nix
    {
      act = "default";
      position = null;
      default = [
        {
          key = "modules.homeManager.caisson/default";
          level = null;
          file = null;
          project = null;
        }
        {
          key = "modules.homeManager.caisson/nixos-parent";
          level = [
            {
              type = "system";
              name = "x86_64-linux";
            }
            {
              type = "nixos";
              name = "laptop";
            }
          ];
          file = "modules/nixos/default/caisson";
          project = "caisson";
          direct = true;
        }
      ];
      excluded = [ ];
      selected = [
        "modules.homeManager.caisson/default"
        "modules.homeManager.caisson/nixos-parent"
      ];
    }
    ```
  */
  selectionAccountOf =
    { class, args, ... }:
    { lib, manifest }:
    let
      registry = lib.caisson.modules.${class} or { };
      # A refused module (`refusalModule`) has no key; its
      # entry fails with the refusal where it is forced.
      keyOf = module: if isRefusalModule module then raiseRefusal module else readerKeyOf lib module;
      given = args.moduleImports or null;
      extra = args.extraModuleImports or null;
      given' =
        if given != null then
          "moduleImports"
        else if extra != null then
          "extraModuleImports"
        else
          null;
      defaults = keptDefaultSelectionOf class { inherit lib manifest; } args registry;
      # The entry of the account for a pair of the default selection
      # or of its exclusions.
      entryOf =
        pair:
        if pair.entry == null then
          {
            key = keyOf pair.module;
            level = null;
            file = null;
            project = null;
          }
        else
          {
            key = keyOf pair.module;
            inherit (pair.entry) level file;
            project = pair.entry.project or null;
          }
          // (if pair.entry.nearest or false then { nearest = true; } else { })
          // (if pair.entry.direct or false then { direct = true; } else { });
    in
    {
      act =
        if given != null then
          "reset"
        else if extra != null then
          "appended"
        else
          "default";
      position = if given' == null then null else positionOf (builtins.unsafeGetAttrPos given' args);
      default = builtins.map entryOf defaults.kept;
      # Each keyed entry once, by the first exclusion that matched it.
      # A refused entry stays in its position and fails where that
      # entry is forced.
      excluded =
        builtins.map entryOf
          (builtins.foldl'
            (
              listed: pair:
              if isRefusalModule pair.module then
                listed // { pairs = listed.pairs ++ [ pair ]; }
              else
                let
                  key = readerKeyOf lib pair.module;
                in
                if builtins.elem key listed.keys then
                  listed
                else
                  {
                    keys = listed.keys ++ [ key ];
                    pairs = listed.pairs ++ [ pair ];
                  }
            )
            {
              keys = [ ];
              pairs = [ ];
            }
            defaults.excluded
          ).pairs;
      selected = builtins.map keyOf (selectedModulesOf class { inherit lib manifest; } args registry);
    };

  # The selection of a configuration over the registry of its class,
  # from the arguments of the configuration, as a function of that
  # registry: what `moduleImports` selects, and with none
  # given the default of the class, every entry named `default`
  # followed by what the configurations above it added for the
  # class (`caisson.forChildren.extraDefaultModuleImports`), then
  # what they added for the nearest configurations of the class
  # where this configuration is one of them
  # (`caisson.forNearestChildren.extraDefaultModuleImports`), then
  # what its parent, and the configurations above a structural
  # parent (`directLevelsOf`), added for its direct children
  # (`caisson.forDirectChildren.extraDefaultModuleImports`), each
  # applied to the lib of the configuration. The modules the
  # exclusions match are removed from that default before it is
  # imported (`keptDefaultSelectionOf`). Beside `moduleImports`, the
  # refused modules of that default and the refused exclusions are
  # imported after what `moduleImports` selects, so the outputs fail
  # where the `moduleImports` account fails.
  #
  # `extraModuleImports` of the configuration is appended to
  # either: it adds to the selection where `moduleImports`
  # replaces it, so a configuration that adds a module keeps the
  # default of its class.
  #
  # `moduleImports` and `extraModuleImports` are functions of the
  # lib of the configuration, as every selection is, and name
  # registry entries through it:
  # `lib: [ lib.caisson.modules.nixos.<name> ]`. `registry` is the
  # registry of the class in that lib, whose entries named
  # `default` start the default.
  #
  # The modules a configuration imports are these followed by the
  # refusals of its tag arguments (`moduleImportsOf`).
  selectedModulesOf =
    class:
    { lib, manifest }:
    args: registry:
    let
      given = args.moduleImports or null;
      extra = args.extraModuleImports or null;
      # The configuration, as the refusals name it. A package config
      # gives the manifest of the lib with the type `nixpkgs` and the
      # name of the package config, so it is named as a package config.
      configurationText =
        let
          named = if manifest ? name then " `${toString manifest.name}`" else "";
        in
        if manifest.type == "nixpkgs" then
          "the package config${named}"
        else
          "the ${manifest.type} ${
            if final.caisson.integrations.isCaissonTop manifest then "top " else ""
          }configuration${named}";
      defaults =
        builtins.map (pair: pair.module)
          (keptDefaultSelectionOf class { inherit lib manifest; } args registry).kept;
      applied =
        name:
        let
          position = builtins.unsafeGetAttrPos name args;
        in
        appliedSelection {
          context =
            if position == null then
              configurationText
            else
              "${configurationText}, in `${inSource position.file}` at line number ${toString position.line}";
          inherit name class;
        } lib;
    in
    (
      if given != null then
        applied "moduleImports" given ++ builtins.filter isRefusalModule defaults
      else
        defaults
    )
    ++ (if extra == null then [ ] else applied "extraModuleImports" extra);

  # The selection is `selectedModulesOf`, and the refusals of the tag
  # arguments are `tagArgumentRefusalsOf`. A tag argument is needed
  # neither to find the configurations nor to evaluate one, so the
  # configuration is evaluated without its refusal for its children,
  # its exports, and its checks, and its outputs alone fail.
  /**
    The modules that a configuration selects from its class registry,
    so an integration can hand them to its evaluator. See
    [Module order](../concepts/configurations-and-modules.md#module-order).

    `moduleImportsOf class given args registry` takes these arguments
    of the configuration from `args`:

    - `moduleImports` replaces the class default. When it is not
      given, the selection is that default. The default is each entry
      named `default`, followed by what the configurations above added
      with `caisson.forChildren.extraDefaultModuleImports`, then with
      `caisson.forNearestChildren.extraDefaultModuleImports`, then
      with `caisson.forDirectChildren.extraDefaultModuleImports`.
      Within each, those from the configurations furthest up come
      first, and each is applied to the lib that the evaluation runs
      on.
    - `extraModuleImports` is added to the end of the selection,
      whichever it is. A configuration that adds a module with it
      keeps its class default.
    - `excludedDefaultModuleImports` removes modules from the default
      when `moduleImports` is not given. The default also loses each
      module that the configurations above excluded with
      `caisson.forChildren.excludedDefaultModuleImports`,
      `caisson.forNearestChildren.excludedDefaultModuleImports`, or
      `caisson.forDirectChildren.excludedDefaultModuleImports`. Each
      excluded module is matched by its registry key. An excluded
      module that the default does not contain changes nothing, and
      `extraModuleImports` still adds an excluded module. An exclusion
      refuses a module with no registry key.
    - `tags`, `extraTags`, and `excludedDefaultTags` select no
      modules. The refusal of each that is not a list of strings ends
      the list, so the configuration's outputs fail with it.

    `moduleImports` and `extraModuleImports` are functions that take
    the lib that the evaluation runs on and return modules, such as
    `lib: [ lib.caisson.modules.<class>.<name> ]`. Every integration
    constructor takes them.

    `moduleImports`, `extraModuleImports`, and each addition through
    `caisson.forChildren`, `caisson.forNearestChildren`, or
    `caisson.forDirectChildren` each refuse a module registered in
    another class. The message names the module by its registry key
    and class, and names the class that the selection is for. A module
    in the `generic` class states no class, and every selection takes
    it. `moduleImports` and `extraModuleImports` take a module that is
    not from the registry as it is.

    # Inputs

    `class`

    : The class of the configuration, such as `"nixos"`.

    `given`

    : The `{ lib, manifest }` for the current evaluation.

    `args`

    : The arguments that the configuration was constructed with.

    `registry`

    : The class registry in the lib that the evaluation runs on. Its
      entries named `default` start the default.

    # Type

    ```
    moduleImportsOf ::
      String
      -> { lib :: Lib; manifest :: Manifest; }
      -> AttrSet
      -> AttrsOf Module
      -> [Module]
    ```

    # Examples

    In a library that registers the nixos modules `default` and
    `laptop` and lists `caisson`, for a configuration that the
    configurations above add nothing to:

    ```nix
    moduleImportsOf "nixos" given {
      extraModuleImports = lib: [ lib.caisson.modules.nixos.laptop ];
    } lib.caisson.modules.nixos
    => [
      lib.caisson.modules.nixos."caisson/default"
      lib.caisson.modules.nixos.default
      lib.caisson.modules.nixos.laptop
    ]
    ```
  */
  moduleImportsOf =
    class: given: args: registry:
    selectedModulesOf class given args registry ++ tagArgumentRefusalsOf class args;

  # The refusal of the tag argument `name` (`tags`, `extraTags`, or
  # `excludedDefaultTags`) of a configuration of `class` constructed
  # with `args`, as a `refusalModule`, or null where the argument is
  # absent or is a list of strings. The message names the argument,
  # the class, the file and line number of the argument where
  # `builtins.unsafeGetAttrPos` gives them, and the type of the
  # value. For a list, it names the position and type of the first
  # element that is not a string.
  tagArgumentRefusalOf =
    class: args: name:
    let
      given = args.${name} or null;
      position = builtins.unsafeGetAttrPos name args;
      where =
        if position == null then
          ""
        else
          ", in `${inSource position.file}` at line number ${toString position.line},";
      refused =
        what:
        refusalModule ''
          The `${name}` argument of a ${toString class} configuration${where} is a list of strings, but
          ${what}.
        '';
      wrong = final.lists.findFirstIndex (element: !builtins.isString element) null given;
    in
    if given == null then
      null
    else if !builtins.isList given then
      refused "it is of type `${builtins.typeOf given}`"
    else if wrong != null then
      refused "its element number ${toString (wrong + 1)} is of type `${builtins.typeOf (builtins.elemAt given wrong)}`"
    else
      null;

  # The refusals of the tag arguments of a configuration of `class`
  # constructed with `args` (`tagArgumentRefusalOf`), one for each of
  # `tags`, `extraTags`, and `excludedDefaultTags` that is given and
  # is not a list of strings.
  tagArgumentRefusalsOf =
    class: args:
    builtins.filter (refusal: refusal != null) (
      builtins.map (tagArgumentRefusalOf class args) [
        "tags"
        "extraTags"
        "excludedDefaultTags"
      ]
    );

  # The tags of a configuration of `class` constructed with `args`,
  # managed as its module selection is, sorted and each once. The
  # default tags are the tags the levels above added for the class
  # (`defaultTags` of the manifest, from `extraDefaultTags` of
  # `caisson.forChildren`, `caisson.forNearestChildren`, and
  # `caisson.forDirectChildren`), less those the levels above
  # excluded (`excludedDefaultTags` of the manifest) and those the
  # `excludedDefaultTags` argument names. The `tags` argument
  # replaces the default tags, and the `extraTags` argument adds to
  # whichever applies. Excluding a tag that the default tags do not
  # hold is not an error. A configuration with no class gets no
  # default tags. Beside `tags`, the `excludedDefaultTags` argument
  # removes nothing and is checked.
  #
  # Guard: each of the three arguments is a list of strings. Another
  # value is refused with the refusal `tagArgumentRefusalOf` gives,
  # which also fails the configuration's outputs.
  tagsOf =
    class:
    { manifest }:
    args:
    let
      argument =
        name:
        let
          refusal = tagArgumentRefusalOf class args name;
        in
        if refusal != null then raiseRefusal refusal else args.${name} or [ ];
      entries = field: if class == null then [ ] else ((manifest.${field} or { }).${class} or [ ]);
      tagsIn = field: builtins.concatMap (entry: entry.tags) (entries field);
      excludedArgument = argument "excludedDefaultTags";
      excluded = tagsIn "excludedDefaultTags" ++ excludedArgument;
      # The `excludedDefaultTags` argument is checked whether or not
      # it removes a tag.
      defaults = builtins.seq excludedArgument (
        if (args.tags or null) == null then
          builtins.filter (tag: !(builtins.elem tag excluded)) (tagsIn "defaultTags")
        else
          argument "tags"
      );
    in
    final.lists.unique (builtins.sort builtins.lessThan (defaults ++ argument "extraTags"));
}
