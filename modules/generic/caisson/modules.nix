# SPDX-License-Identifier: MIT
{
  config,
  lib,
  ...
}:
let
  # The registered modules, each as the inner module of its entry in
  # the registry of the library, keyed
  # `registered.modules.<class>.<name>@<project>` with the name the
  # entry has in the registry of the project that registered it
  # (`lib.caisson.modules`). An exported module carries that key, under
  # whatever name a selector exports it, so a flake that takes the
  # module from this project and from the project that registered it
  # imports it once. A module the library does not key is exported as
  # registered.
  registeredModules = builtins.mapAttrs (
    class:
    builtins.mapAttrs (
      name: module:
      let
        keyed = (lib.caisson.modules.${class} or { }).${name} or null;
      in
      if keyed == null then module else builtins.head keyed.imports
    )
  ) config.caisson.manifest.modules;

  # The project each registered module came from, per class and name:
  # null for a module this composition registers itself.
  moduleProjects = config.caisson.manifest.moduleProjects or { };

  # The modules of a class this composition registers itself: a module
  # a consumed project contributed (`<project>/<name>`) leaves only when
  # a selector names it.
  localModules = class: lib.filterAttrs (name: _: (moduleProjects.${class}.${name} or null) == null);

  # A setting for a class that has no registered module is refused
  # (classKeys.nix), and is never forced here.
  settings = config.caisson.modules;

  # The settings of a class: `export.enabled`, and `exported`, the
  # function that selects the modules to export, the modules the
  # composition registers itself when null. A class no module sets
  # takes the defaults without an evaluation.
  settingsOf =
    class:
    let
      set =
        settings.${class} or {
          export.enabled = true;
          exported = null;
        };
    in
    {
      inherit (set.export) enabled;
      exported = if set.exported == null then localModules class else set.exported;
    };

  classSettingsType = lib.types.submodule {
    options = {
      export.enabled = lib.mkOption {
        type = lib.types.bool;
        default = true;
        description = "Whether the modules of the class are exported.";
      };
      exported = lib.mkOption {
        type = lib.types.nullOr lib.types.raw;
        default = null;
        description = ''
          The function from the registered modules of the class to the
          modules to export. Null selects the modules that the
          composition registers itself for the class.
        '';
      };
    };
  };

  exportedClassModules = builtins.mapAttrs (
    class: classModules:
    let
      classSettings = settingsOf class;
    in
    if classSettings.enabled then classSettings.exported classModules else { }
  ) registeredModules;
in
{
  # The export settings of each class, in a single option holding all
  # classes, an attribute set of submodules, so a class no module sets
  # costs nothing to evaluate in any configuration.
  options.caisson.modules = lib.mkOption {
    type = lib.types.lazyAttrsOf classSettingsType;
    default = { };
    example = lib.literalExpression ''
      {
        nixos.exported = modules: { inherit (modules) desktop; };
        homeManager.export.enabled = false;
      }
    '';
    description = ''
      With this option, a project chooses which of its registered
      modules it exports, class by class. A project that lists this
      project in `projects` gets those modules.

      The option holds the export settings for each module class in the
      composition. Each class takes two settings:

      - `caisson.modules.<class>.export.enabled`, a boolean, `true`
        unless set, turns the export of the class's modules on or off.
      - `caisson.modules.<class>.exported` is a function from the
        registered modules of the class to the modules to export. It
        receives the modules registered for the class and returns the
        modules to export, which are exported as the function returns
        them. Its default returns the modules that the composition
        registers itself for the class. A module that came from an
        entry of `projects`, registered as `<project>/<name>`, is
        exported only when the function names it.

      The composition has a class when a module is registered for it,
      in the module registry in the library or in the registry in this
      configuration's manifest. An integration can declare a class that
      has no registered module. The composition does not have such a
      class. A setting for another class is refused in the configuration
      that sets it, with an error that names the closest class and lists
      the classes. The refusal fails only the outputs built from that
      configuration. A setting other than `export.enabled` and
      `exported` is an option that does not exist, refused when the
      exports are forced. A misspelled class name or setting name is
      therefore an error.

      The settings for every class are held in this single option, an
      attribute set by class of submodules, so a class that no module
      sets costs nothing to evaluate. The settings are options: a
      priority such as `mkDefault` takes effect on either of them,
      equal `export.enabled` definitions merge, and `exported`
      definitions for the same class conflict rather than merge.

      The selected modules are the exported modules. They are in the
      manifest, and `mkLib` takes them from there for each entry of
      `projects`. The exported modules are also published under
      `flake.modules.<class>`, and
      [`caisson.flakeOutputs.modules`](#caissonflakeoutputsmodules)
      selects which of them. For the `"flake"` class, the published
      modules are also copied to `flake.flakeModules`.
    '';
  };

  config.caisson.exports.modules = exportedClassModules;
}
