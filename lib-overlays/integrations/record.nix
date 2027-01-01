# SPDX-License-Identifier: MIT
#
# Fields of the record of a configuration: its `declaration` events, the
# additions and tags of the configurations above it, and its namespaces.
{
  final,
  closure-lib,
  h,
}:
let
  inherit (h)
    additionsOf
    inSource
    projectOfFile
    readerKeyOf
    registryPartsOf
    ;
in
{
  /**
    The `declaration` events that record the modules an integration's
    evaluator receives.

    `declarationEventsOf { lib, modules }` gives an event for each
    element of `modules`, the list that the integration hands its
    evaluator, in that order. The ecosystem's module list is the single
    event of its `ecosystemUnit`.
    [`mkModuleConfiguration`](lib-caisson-integrations.md#lib.caisson.integrations.mkModuleConfiguration)
    records them in the manifest history from the `modules` that
    `evaluate` returns (see [`manifest`](lib.md#manifest)). `lib`'s
    project is the `name` that its library manifest records.
    Each event's `key` and `origin` depend on the module:

    | Module | `key` | `origin.project` | `origin.file` |
    | --- | --- | --- | --- |
    | an `ecosystemUnit` | the unit's `key` | the unit's `project` | the unit's `file` |
    | keyed `modules.<class>.<name>@<project>`, from the module registry | the key of the entry of `lib` that holds the module, as the selection account names it (`readerKeyOf`) | the project that registered the module, or null where the key gives none | the module's file |
    | keyed `configs.<integration>.<name>@<project>`, from the registry of configurations | `configs.<integration>.<name>` | the project that registered it, or `lib`'s project | the module's file |
    | keyed `caisson.<…>`, a module of caisson | the module's key | `caisson` | the module's file |
    | a path | the path | `lib`'s project | the path |
    | any other module | `inline/<index>` | `lib`'s project | the module's file, or null |

    A module's file is the path, the `_file` of an attribute set, or
    the file of the single module that a wrapper imports. A file
    inside a source in the Nix store is written relative to that
    source, the way a project's files are named in the project. The
    key of a module from the module registry names the entry of `lib`
    that wraps the module, whichever library the module was taken
    from. The module `nixos-parent` that caisson's library adds is
    `modules.homeManager.caisson/nixos-parent` in a library that lists
    caisson as `caisson`. A module that no entry of `lib` wraps is
    keyed `registered.modules.<class>.<name>@<project>`, with its name
    in the registry of the project that registered it. The registry
    name in the key of a configuration is the name that the registry
    it was taken from gives the entry. Every module that caisson adds is keyed,
    so an `inline/<index>` event is a module that the configuration was
    given as a value.

    # Inputs

    Takes an attribute set with these attributes:

    `lib` (Lib; _required_)

    : The library that the configuration is evaluated over.

    `modules` ([Module]; _required_)

    : The modules that the integration hands its evaluator, with the
      ecosystem's module list as an `ecosystemUnit`.

    # Type

    ```
    declarationEventsOf ::
      { lib :: Lib; modules :: [Module]; }
      -> [
        {
          operation :: String;
          key :: String;
          origin :: { project :: Null | String; file :: Null | String; };
        }
      ]
    ```
  */
  declarationEventsOf =
    { lib, modules }:
    let
      libManifest = lib.caisson-core.libManifest or { };
      project = libManifest.name or null;
      readerKey = readerKeyOf lib;
      # The file of a module, looking through the wrappers that key
      # a module and import it alone.
      fileOf =
        module:
        if builtins.isPath module || builtins.isString module then
          inSource module
        else if builtins.isAttrs module && module ? _file then
          inSource module._file
        else if builtins.isAttrs module && builtins.length (module.imports or [ ]) == 1 then
          fileOf (builtins.head module.imports)
        else
          null;
      keyed = prefix: module: builtins.isAttrs module && lib.hasPrefix prefix (module.key or "");
      eventOf =
        index: module:
        {
          operation = "declaration";
        }
        // (
          if (module._type or null) == "caisson-ecosystem-unit" then
            {
              inherit (module) key;
              origin = {
                inherit (module) project file;
              };
            }
          else if keyed "modules." module then
            let
              registered = registryPartsOf module.key;
            in
            {
              key = readerKey module;
              origin = {
                inherit (registered) project;
                file = fileOf module;
              };
            }
          else if keyed "configs." module then
            let
              registered = registryPartsOf module.key;
            in
            {
              inherit (registered) key;
              origin = {
                project = if registered.project == null then project else registered.project;
                file = fileOf module;
              };
            }
          else if keyed "caisson." module then
            {
              inherit (module) key;
              origin = {
                project = "caisson";
                file = fileOf module;
              };
            }
          else if builtins.isPath module then
            {
              key = inSource module;
              origin = {
                inherit project;
                file = inSource module;
              };
            }
          else
            {
              key = "inline/${toString index}";
              origin = {
                inherit project;
                file = fileOf module;
              };
            }
        );
    in
    lib.imap0 eventOf modules;

  # The entries of the option `field` of a container of options,
  # `caisson.forChildren`, `caisson.forNearestChildren`, or
  # `caisson.forDirectChildren`, as caisson-core takes them: the
  # additions to the default selections that
  # `extraDefaultModuleImports` gives, or the modules
  # `excludedDefaultModuleImports` removes from them, by
  # class, a list holding an entry for each definition of the class
  # that the value of the option is merged from, with the selection
  # it defines, its file, and the project whose source holds the file
  # (`projectOfFile`), null where no source holds it. The definitions
  # are those the module system merges: `mkIf` and `mkMerge` are
  # discharged, the
  # definitions of the highest priority (`mkOverride`, `mkDefault`,
  # `mkForce`) are kept, and they are sorted by `mkOrder`.
  # `containerOptions` are the options of the container and
  # `containerConfig` its values.
  additionsOf =
    field: containerOptions: containerConfig:
    let
      option = containerOptions.${field};
    in
    builtins.mapAttrs (
      class: _selection:
      builtins.map
        (definition: {
          select = definition.value;
          file = inSource definition.file;
          project = projectOfFile definition.file;
        })
        (final.modules.mergeDefinitions (option.loc ++ [ class ]) option.type.nestedTypes.elemType (
          builtins.concatMap (
            definition:
            if definition.value ? ${class} then
              [
                {
                  inherit (definition) file;
                  value = definition.value.${class};
                }
              ]
            else
              [ ]
          ) option.definitionsWithLocations
        )).defsFinal
    ) containerConfig.${field};

  # The entries of the option `field` of a container of options, the
  # tags that `extraDefaultTags` adds to the default tags or that
  # `excludedDefaultTags` removes from them, as caisson-core takes
  # them: by class, a `{ tags; file; project; }` entry for each
  # definition of the class, evaluated as `additionsOf` evaluates a definition.
  tagEntriesOf =
    field: containerOptions: containerConfig:
    builtins.mapAttrs (
      _:
      builtins.map (entry: {
        tags = entry.select;
        inherit (entry) file project;
      })
    ) (additionsOf field containerOptions containerConfig);

  /**
    The attribute names under a library's `lib.caisson` and
    `lib.caisson-core`, so a manifest records which functions an
    evaluation had.

    Each configuration manifest records them as `namespaces`, for the
    library that its evaluation runs on. Each package config manifest
    and each package set manifest records them for the library the
    package config is declared under. `caisson` has an entry for
    each attribute in `lib.caisson`. The entry lists the names in that
    attribute when it is an attribute set, and is null when it is not.
    `caisson-core` lists the names in `lib.caisson-core`. They are
    names alone. Recording them forces each attribute of `lib.caisson`
    only far enough to tell whether it is an attribute set, and forces
    no attribute of `lib.caisson-core`.
    `namespaces.caisson.nixos` lists `mkConfiguration`,
    `mkConfigurationWithEcosystemArgs`, `mkModule`, and the other names
    under `lib.caisson.nixos`.

    # Inputs

    `lib`

    : The library that an evaluation runs on.

    # Type

    ```
    namespacesOf ::
      Lib -> { caisson :: AttrSet; caisson-core :: [String]; }
    ```
  */
  namespacesOf =
    lib:
    let
      namesOf =
        value:
        let
          isSet = builtins.tryEval (builtins.isAttrs value);
        in
        if isSet.success && isSet.value then builtins.attrNames value else null;
    in
    {
      caisson = builtins.mapAttrs (_: namesOf) (lib.caisson or { });
      caisson-core = builtins.attrNames (lib.caisson-core or { });
    };
}
