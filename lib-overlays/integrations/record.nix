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
    registryPartsOf
    ;
in
{
  # The `declaration` events of a configuration: an event for each
  # element of `modules`, the list the integration hands the
  # evaluator, in that order, with the module list of the ecosystem
  # as the single event of its `ecosystemUnit`. A module selected
  # from the registry carries its registry key in its module key
  # (`lib.caisson.modules`): the event is keyed by the registry key,
  # with the name the registry it was read from gives the entry, and
  # its origin is the project that registered the module and the
  # file of the module, where the module has a file. An entry of a
  # listed project read from the registry of the flake is therefore
  # `modules.<class>.<project>/<name>`, and the same entry read from
  # the library of that project is `modules.<class>.<name>`. A
  # configuration module taken from the registry of configurations
  # is keyed `configs.<integration>.<name>` (`configModuleOf`): the event
  # carries that key, and its origin is the project of the lib and
  # the file of the registered configuration. A module of caisson
  # itself is keyed `caisson.<…>`, and its project is caisson. A
  # module given as a path is keyed by the path, and any other
  # module by its position in the list, `inline/<index>`, with the
  # file the module names, where it names a file. Every module
  # caisson adds is keyed, so an `inline/<index>` event is a module
  # the configuration was given as a value. A file inside
  # a source in the Nix store is written relative to that source,
  # the way a project's files are named in the project. `lib` is the
  # lib the configuration is evaluated over.
  declarationEventsOf =
    { lib, modules }:
    let
      libManifest = lib.caisson-core.libManifest or { };
      project = libManifest.name or null;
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
              inherit (registered) key;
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
  # definition of the class, read as `additionsOf` reads a definition.
  tagEntriesOf =
    field: containerOptions: containerConfig:
    builtins.mapAttrs (
      _:
      builtins.map (entry: {
        tags = entry.select;
        inherit (entry) file project;
      })
    ) (additionsOf field containerOptions containerConfig);

  # The names of the namespaces of the lib a configuration runs on, as
  # its manifest records them under `namespaces`: for each entry of
  # `lib.caisson`, the names of its attributes where it is an
  # attribute set and null where it is not, and the names of
  # `lib.caisson-core`. Names only, so nothing is forced past the
  # keys of the namespaces.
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
