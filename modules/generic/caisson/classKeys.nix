# SPDX-License-Identifier: MIT
#
# The refusal of a key that names no class, in the options keyed by
# class: `extraDefaultModuleImports`, `excludedDefaultModuleImports`,
# `extraDefaultTags`, `excludedDefaultTags`, and
# `unsafeCrossChildReferences` of `caisson.forChildren`, `caisson.forNearestChildren`, and
# `caisson.forDirectChildren`, whose keys are classes of
# configurations, and `caisson.modules`, whose keys are classes of
# registered modules.
#
# A key of `caisson.modules` is a class that has a registered module,
# in the registry of the library or in the registry the manifest of
# this configuration holds. A key of the other options is the class of
# the configurations of an integration
# (`lib.caisson.integrations.configurationClasses`), of the library or
# of caisson, or a class with a registered module other than generic.
# The classes of the integrations of caisson are taken whether or not
# the library composes those integrations: the default module of a
# NixOS configuration adds a module for the hjem configurations nested
# in it, in a library with no hjem integration too. No configuration
# is of the class generic, so a key `generic` is refused with that
# reason and with no closest class, and the message says to name the
# class of the configurations the value is for. In
# `extraDefaultModuleImports` and `excludedDefaultModuleImports`, it
# also says why: a module of the class generic is
# taken in a configuration of any class, so it is added under the
# class of the configurations it is for, and excluded under the
# class of the configurations it is excluded from.
#
# The refusal names the option, the key, the files that set it, the
# classes there are, and the class closest to the key. A definition
# in the inline module of this configuration, and one the module
# system records no file for, the refusal names as the inline module of
# this configuration, with its path, as the errors of the module
# system name a definition in that module. It is raised
# where the check of definitions of options that do not exist runs
# (`lib.caisson.integrations.refusalModuleRaising`), so it fails the
# outputs of this configuration alone. caisson takes the child
# configurations, the exports, and the checks of this configuration
# from the evaluation with that check off, which does not force the
# refusal.
{ closure-lib }:
{
  config,
  lib,
  options,
  ...
}:
let
  integrations = closure-lib.caisson.integrations;

  evalManifest = lib.caisson-core.evalManifest;
  moduleClasses = lib.lists.unique (
    builtins.attrNames (lib.caisson.modules or { })
    ++ builtins.attrNames (if evalManifest == null then { } else evalManifest.modules or { })
  );

  configurationClasses = builtins.filter (class: class != "generic") (
    lib.lists.unique (
      integrations.configurationClasses
      ++ ((lib.caisson.integrations or { }).configurationClasses or [ ])
      ++ moduleClasses
    )
  );

  # The options keyed by class, each with the classes its keys are
  # taken from and what a key that is not among them lacks.
  keyed =
    builtins.concatMap
      (
        container:
        builtins.map
          (name: {
            path = [
              container
              name
            ];
            classes = configurationClasses;
            what = "no integration evaluates configurations of that class, and no module is registered for it";
            # A key that names the class of modules and of no
            # configuration, with what it lacks.
            generic =
              if name == "extraDefaultModuleImports" then
                "no configuration is of the class `generic`. A module of the class `generic` is taken in a configuration of any class, so add it under the class of the configurations it is for"
              else if name == "excludedDefaultModuleImports" then
                "no configuration is of the class `generic`. A module of the class `generic` is taken in a configuration of any class, so exclude it under the class of the configurations it is excluded from"
              else if name == "unsafeCrossChildReferences" then
                "no configuration is of the class `generic`, so name the class of the configurations the setting is for"
              else
                "no configuration is of the class `generic`, so name the class of the configurations the tags are for";
          })
          [
            "extraDefaultModuleImports"
            "excludedDefaultModuleImports"
            "extraDefaultTags"
            "excludedDefaultTags"
            "unsafeCrossChildReferences"
          ]
      )
      [
        "forChildren"
        "forNearestChildren"
        "forDirectChildren"
      ]
    ++ [
      {
        path = [ "modules" ];
        classes = moduleClasses;
        what = "no module is registered for that class";
        generic = null;
      }
    ];

  # The keys of `value`, the value of `option`, that name no class of
  # `classes`, each with the files of the definitions that set it. A
  # definition under `mkIf`, `mkMerge`, `mkOverride`, or `mkOrder` is
  # looked through. A key that no definition looked through so sets is
  # attributed to every file of the option.
  unknownOf =
    option: value: classes:
    let
      keysOf =
        value:
        if (value._type or null) == "if" then
          (if value.condition then keysOf value.content else [ ])
        else if (value._type or null) == "merge" then
          builtins.concatMap keysOf value.contents
        else if (value._type or null) == "override" || (value._type or null) == "order" then
          keysOf value.content
        else if builtins.isAttrs value then
          builtins.attrNames value
        else
          [ ];
      definitions = builtins.map (definition: {
        inherit (definition) file;
        keys = keysOf definition.value;
      }) option.definitionsWithLocations;
      filesOf =
        key:
        lib.lists.unique (
          builtins.map (definition: definition.file) (
            builtins.filter (definition: builtins.elem key definition.keys) definitions
          )
        );
    in
    builtins.map (
      key:
      let
        files = filesOf key;
      in
      {
        inherit key;
        files = if files == [ ] then option.files else files;
      }
    ) (builtins.filter (key: !(builtins.elem key classes)) (builtins.attrNames value));

  # The class of `classes` with the fewest edits from `key`, the first
  # in order of those with as few.
  closestOf =
    key: classes:
    (builtins.foldl' (
      best: class:
      let
        distance = lib.strings.levenshtein key class;
      in
      if best == null || distance < best.distance then { inherit class distance; } else best
    ) null (builtins.sort builtins.lessThan classes)).class;

  # Where a definition is, by its file (`integrations.showDefinitionFile`),
  # which names the inline module of a configuration with its path
  # (`integrations.inlineModuleFile`). A definition the module system
  # records no file for is in the inline module of this configuration.
  showFile =
    file:
    if file != "<unknown-file>" then
      integrations.showDefinitionFile file
    else if evalManifest == null then
      "an inline module"
    else
      integrations.inlineModuleFile evalManifest;

  messageOf =
    {
      path,
      classes,
      what,
      generic,
    }:
    unknown:
    let
      option = "caisson.${builtins.concatStringsSep "." path}";
      sorted = builtins.sort builtins.lessThan classes;
      isGeneric = generic != null && unknown.key == "generic";
    in
    ''
      `${option}` has the key `${unknown.key}`, in ${
        lib.concatMapStringsSep ", " showFile (lib.lists.unique unknown.files)
      }, and ${if isGeneric then generic else what}. ${
        if classes == [ ] then
          "There are no classes."
        else if isGeneric then
          "The classes are: ${builtins.concatStringsSep ", " sorted}."
        else
          "The closest class is `${closestOf unknown.key classes}`. The classes are: ${builtins.concatStringsSep ", " sorted}."
      }
    '';

  refusals = builtins.concatMap (
    entry:
    builtins.map (messageOf entry) (
      unknownOf (lib.attrByPath entry.path null options.caisson) (lib.attrByPath entry.path { }
        config.caisson
      ) entry.classes
    )
  ) keyed;
in
{
  config._module.check =
    lib.mkIf (refusals != [ ])
      (integrations.refusalModuleRaising (throw (builtins.head refusals)))._module.check;
}
