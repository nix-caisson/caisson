# SPDX-License-Identifier: MIT
#
# The ecosystem source of a configuration: its resolution, its refusal,
# and its account, and the `declaration` events of the modules of an
# ecosystem source.
{
  final,
  closure-lib,
  h,
}:
let
  inherit (h)
    checkEcosystemSrc
    ecosystemAccountOf
    ecosystemSourceOf
    ecosystemSrcRefusalOf
    ecosystemUnit
    ecosystemUserOf
    notAFunctionRefusalOf
    resolvedEcosystemSrc
    selectedEcosystemSrc
    ;

  # The configuration argument that selects the source of
  # `ecosystem`: the record's `argument`, which is null when no argument
  # selects the source, or `ecosystemSrc` when the record has no
  # `argument`.
  argumentOf = ecosystem: ecosystem.argument or "ecosystemSrc";
in
{
  # The source that a configuration selects for `ecosystem` with the
  # argument that `argumentOf` gives. The argument is a function of the
  # dependencies passed to mkLib, as `defaultEcosystemSrc` on mkLib
  # is, so a configuration chooses among the dependencies the flake
  # pins. The source is null when the configuration passes no such
  # argument. `manifest` is the configuration's manifest, whose
  # `dependencies` the argument selects from.
  selectedEcosystemSrc =
    ecosystem: manifest: explicit:
    if explicit == null then
      null
    else if builtins.isFunction explicit then
      explicit (manifest.dependencies or { })
    else
      throw (notAFunctionRefusalOf ecosystem explicit);

  # The message that refuses a selection for `ecosystem` that is not a
  # function, or null where the selection is a function or is absent.
  notAFunctionRefusalOf =
    ecosystem: explicit:
    let
      argument = argumentOf ecosystem;
    in
    if explicit == null || builtins.isFunction explicit then
      null
    else
      ''
        ${ecosystem.context}: `${argument}` is a function of the dependencies passed to mkLib that
        returns the source to use, `${argument} = dependencies: dependencies.<name>;`,
        but got a ${builtins.typeOf explicit}.
      '';

  resolveEcosystemSrc =
    ecosystem: args:
    let
      refusal = ecosystemSrcRefusalOf ecosystem args;
    in
    if refusal == null then resolvedEcosystemSrc ecosystem args else throw refusal;

  # The message that refuses the source `resolveEcosystemSrc`
  # resolves from the same arguments, or null where the source holds
  # every file and publishes every attribute the ecosystem lists. An
  # `ecosystemSrc` that is not a function is refused before any
  # source is resolved (`notAFunctionRefusalOf`). A miss throws, as
  # in `resolveEcosystemSrc`. The account of a
  # source (`ecosystemAccountOf`) carries it as `refusal`, which
  # `mkModuleConfiguration` reads to confine a refused source to
  # the configuration that reads it.
  ecosystemSrcRefusalOf =
    {
      # the integration's name for its ecosystem, e.g. "nixpkgs"
      name,
      # names the caller in the messages, e.g.
      # "lib.caisson.nixos.mkConfiguration"
      context,
      # the configuration argument that selects the source, e.g.
      # "microvmSrc", or null when no argument selects it
      argument ? "ecosystemSrc",
      # the files the integration reads directly from the source,
      # not those a listed file loads, each a path relative to its
      # root, or a list of such paths of which the source holds one
      holds,
      # the attributes the integration reads from the source, each
      # a list of names
      publishes ? [ ],
    }@ecosystem:
    {
      explicit ? null,
      manifest ? final.caisson-core.libManifest or { },
    }@args:
    let
      notAFunction = notAFunctionRefusalOf ecosystem explicit;
    in
    if notAFunction != null then
      notAFunction
    else
      checkEcosystemSrc {
        inherit
          context
          argument
          holds
          publishes
          ;
        key = name;
        what = ecosystemUserOf manifest;
        source = ecosystemSourceOf (
          ecosystemAccountOf { inherit name context argument; } { inherit explicit manifest; }
        );
      } (resolvedEcosystemSrc ecosystem args);

  # The source the layered resolution finds, unchecked, or the miss.
  resolvedEcosystemSrc =
    { name, context, ... }@ecosystem:
    {
      explicit ? null,
      manifest ? final.caisson-core.libManifest or { },
    }:
    let
      argument = argumentOf ecosystem;
      resolved = final.caisson-core.resolve {
        inherit name;
        explicit = selectedEcosystemSrc ecosystem manifest explicit;
        defaults = manifest.defaultEcosystemSrc or { };
        dependencies = manifest.dependencies or { };
      };
    in
    if resolved != null then
      resolved
    else if argument == null then
      throw ''
        ${context}: no ${name} ecosystem source. Return a `${name}` from the
        `defaultEcosystemSrc` function of the mkLib call, or pin a dependency named
        `${name}` in the `dependencies` passed to mkLib.
      ''
    else
      throw ''
        ${context}: no ${name} ecosystem source. Select one with
        `${argument} = dependencies: dependencies.<name>;` on the configuration,
        return a `${name}` from the `defaultEcosystemSrc` function of the
        mkLib call, or pin a dependency named `${name}` in the `dependencies` passed
        to mkLib.
      '';

  # The check of a resolved ecosystem source (./check-ecosystem-src.nix).
  checkEcosystemSrc = import ./check-ecosystem-src.nix;

  # What an ecosystem source is resolved for, from the manifest it
  # is resolved with, for the messages: a configuration, or the
  # library when the manifest is the manifest of the lib.
  ecosystemUserOf =
    manifest:
    let
      type = manifest.type or "lib";
      name = if manifest ? name && manifest.name != null then "`${toString manifest.name}`" else null;
      system = manifest.system or null;
    in
    if type == "lib" then
      if name == null then "the library" else "the library ${name}"
    else
      "the ${type} configuration ${if name == null then "at the caisson top" else name}${
        if system == null then "" else " for ${system}"
      }";

  # How a configuration came by an ecosystem source, from its
  # account (`ecosystemAccountOf`), for the messages.
  ecosystemSourceOf =
    account:
    let
      by = if account.from == "dependencies" then null else "`${account.from}`";
    in
    if account.source == null then
      "the source that ${by} gives"
    else if by == null then
      "the dependency `${account.source}`"
    else
      "the dependency `${account.source}`, which ${by} selects";

  # `src` when it is a flake, as Nix hands a flake input over and as
  # `pins.flake-compat` makes one, and null for any other source: a
  # path, a `flake = false` input, or a tree another pin system
  # fetched. A flake carries the source info of its tree beside
  # `outPath`: `rev` and `shortRev` for a clean git tree,
  # `dirtyRev` and `dirtyShortRev` for a dirty one, and
  # `lastModifiedDate`. The evaluators of the nixos and darwin
  # classes read it to add what `nixosSystem` and `darwinSystem`
  # add from the flake they are called from.
  flakeSourceOf = src: if builtins.isAttrs src && (src._type or null) == "flake" then src else null;

  # How a configuration came by the source of the ecosystem `name`, as
  # its manifest records it under `ecosystems.<name>`. It takes the
  # arguments `resolveEcosystemSrc` takes and follows the same
  # order. `from` names the declaration that supplied the source:
  # the configuration argument that selects it (`ecosystemSrc`, or the
  # ecosystem's `argument`) for the configuration's selection,
  # `defaultEcosystemSrc` for the selection on mkLib, and
  # `dependencies` for the dependency the flake pins under exactly that name.
  # `source` is the name of that dependency among the pinned dependencies,
  # where `pin` records its revision, or null where a selection
  # builds the value in another way. Reading the account forces no
  # source a selection does not read.
  ecosystemAccountOf =
    {
      name,
      context,
      ...
    }@ecosystem:
    {
      explicit ? null,
      manifest ? final.caisson-core.libManifest or { },
    }:
    let
      dependencies = manifest.dependencies or { };
      account =
        if explicit != null then
          {
            from = argumentOf ecosystem;
            source = final.caisson-core.selectedSourceName {
              inherit dependencies;
              selection = dependencies: selectedEcosystemSrc ecosystem { inherit dependencies; } explicit;
            };
          }
        else if (manifest.defaultEcosystemSrc or { }) ? ${name} then
          {
            from = "defaultEcosystemSrc";
            source = (manifest.defaultEcosystemSrcNames or { }).${name} or null;
          }
        else if dependencies ? ${name} then
          {
            from = "dependencies";
            source = name;
          }
        else
          resolvedEcosystemSrc ecosystem { inherit explicit manifest; };
    in
    # An ecosystem that lists what the integration reads carries
    # the refusal of its source, which the manifest does not record.
    if ecosystem ? holds then
      account // { refusal = ecosystemSrcRefusalOf ecosystem { inherit explicit manifest; }; }
    else
      account;

  # A stand-in, in the `modules` an integration's `evaluate` returns,
  # for the module list of the ecosystem, where the evaluator
  # receives that list: it is recorded as a single `declaration`
  # event, keyed `key` (`nixos`), from the file `file` of the
  # source `project` (`nixpkgs`), rather than an event for each of
  # its modules.
  ecosystemUnit =
    {
      key,
      project,
      file,
    }:
    {
      _type = "caisson-ecosystem-unit";
      inherit key project file;
    };

  # `modules` as an integration returns it for its `declaration`
  # events, when the list it hands the evaluator names modules of
  # the ecosystem by their files in the source `src`: each such
  # module is an `ecosystemUnit` of the source `name`, keyed by
  # that name, with its file inside the source.
  inEcosystem =
    { name, src }:
    builtins.map (
      module:
      let
        string = if builtins.isPath module || builtins.isString module then toString module else null;
        prefix = "${toString src}/";
      in
      if string != null && final.hasPrefix prefix string then
        ecosystemUnit {
          key = name;
          project = name;
          file = final.removePrefix prefix string;
        }
      else
        module
    );
}
