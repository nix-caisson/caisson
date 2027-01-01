# SPDX-License-Identifier: MIT
#
# Re-export: for each integration whose configurations this
# configuration can declare as children (the module of each integration
# declares `caisson.children.<integration>`),
# `caisson.exported.<integration>` selects, from those configurations,
# those this configuration exports to its parent, with the
# configurations each of them exports in turn. They are
# `caisson.exports.configurations` here. It runs in the full
# evaluation, which holds the configurations, and not in the childless
# evaluation, where their results are not readable.
#
# A child configuration has the registries of this configuration, so
# every entry it exports is an entry of the project. None of them is
# merged in here: the registry selectors of the top configuration decide what
# the project exports.
{
  config,
  lib,
  options,
  ...
}:
let

  manifest = lib.caisson-core.evalManifest;

  # The integrations whose configurations a module of this configuration
  # declares. An integration with none declared exports nothing,
  # whatever its `caisson.exported.<integration>` selects, so it is not forced.
  integrations = lib.caisson.integrations.integrationsDeclaringIn options;

  # What each integration's `exported` selected of the configurations
  # declared here, by integration and then name: nothing in the
  # childless evaluation, and nothing in a module evaluation that
  # carries no manifest. A selector that returns anything but
  # configurations declared here is refused.
  selected =
    if manifest == null || manifest.childless then
      { }
    else
      lib.genAttrs integrations (
        integration:
        lib.caisson.integrations.exportedSelectionOf {
          inherit integration manifest;
          option = options.caisson.exported.${integration};
          configurations = config.caisson.children.${integration};
        }
      );

  # What this configuration adds to the export record of what it
  # exports, by integration: its `caisson.exportNote.<integration>`, and the files that
  # define its `caisson.exported.<integration>` with their projects (`definitionPositionOf`).
  # The module system records the file of each definition of an option
  # and not the attribute set the definition is written in. Nix gives
  # the position of an attribute from the attribute set that holds it
  # (`builtins.unsafeGetAttrPos`) and has no builtin that gives the
  # position of a function. A selector is a function, so a position
  # here has the file and a `line` of null. The module system counts
  # the default of an option among its definitions, at
  # the priority of `mkOptionDefault`, with the file that declares the
  # option, so a selector left at its default has no position.
  defaultPriority = (lib.mkOptionDefault null).priority;
  levels = lib.genAttrs integrations (
    integration:
    let
      exported = options.caisson.exported.${integration};
    in
    {
      notes = lib.optional (
        config.caisson.exportNote.${integration} != null
      ) config.caisson.exportNote.${integration};
      code =
        if exported.highestPrio >= defaultPriority then
          [ ]
        else
          builtins.map (
            definition: lib.caisson.integrations.definitionPositionOf definition.file
          ) exported.definitionsWithLocations;
    }
  );

in
{
  config.caisson.exports.configurations = lib.caisson.integrations.entriesOf levels selected;
}
