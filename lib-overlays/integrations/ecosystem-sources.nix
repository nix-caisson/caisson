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
  /**
    The [ecosystem source](../concepts/ecosystem-sources.md) that a
    configuration's argument selects for an ecosystem, or null when it
    selects none.

    `selectedEcosystemSrc` applies the configuration's selection to
    `manifest.dependencies`. That selection is `explicit`, the value of
    the argument that `ecosystem.argument` names. That argument is
    `ecosystemSrc` when the ecosystem has no `argument`. The selection
    is null or a function of `dependencies`, as mkLib's
    `defaultEcosystemSrc` argument is. The function returns null for a
    null `explicit`, and refuses an `explicit` that is not a function.

    # Inputs

    `ecosystem` (AttrSet)

    : The ecosystem, as
      [`resolveEcosystemSrc`](lib-caisson-integrations.md#lib.caisson.integrations.resolveEcosystemSrc)
      takes it. The refusal message names its `context` and its
      `argument`.

    `manifest` (AttrSet)

    : The configuration's manifest. The selection chooses from its
      `dependencies`.

    `explicit` (Null | (AttrSet -> a))

    : The configuration's selection.

    # Type

    ```
    selectedEcosystemSrc ::
      {
        context :: String;
        argument? :: Null | String;
        ...
      }
      -> AttrSet
      -> Null | (AttrSet -> a)
      -> Null | a
    ```

    # Examples

    ```nix
    selectedEcosystemSrc {
      name = "nixos";
      context = "caisson.nixos";
    } manifest (dependencies: dependencies.nixpkgs-stable)
    => manifest.dependencies.nixpkgs-stable
    ```
  */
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
        but got ${if builtins.isInt explicit then "an" else "a"} ${builtins.typeOf explicit}.
      '';

  /**
    The resolved and checked source tree for an integration's
    ecosystem, such as the nixpkgs checkout for NixOS.

    `resolveEcosystemSrc` finds an ecosystem source in the order that
    [Ecosystem sources](../concepts/ecosystem-sources.md) describes:

    1. [`selectedEcosystemSrc`](lib-caisson-integrations.md#lib.caisson.integrations.selectedEcosystemSrc)
       applied to the configuration's selection;
    2. the source that `defaultEcosystemSrc dependencies` returns for
       the name;
    3. the pinned source named exactly `<name>`.

    When none of these provides a source, the function throws a
    message that names the caller and the places it looked. That
    message, and the refusal below, name `argument` as the first place.
    Where `argument` is null, they name `defaultEcosystemSrc` and the
    dependency named by the key alone.

    The function refuses a source that lacks a file listed in `holds`
    or an attribute listed in `publishes`. The refusal names the
    caller, the key, the configuration that `manifest` describes, the
    source, how it was selected, and each file or attribute it lacks.
    An integration lists in `holds` every file it reads directly from
    the source. It lists in `publishes` every attribute it reads from
    the source. A source for another ecosystem is therefore refused
    before the evaluator reads it. `holds` leaves out a file that a
    listed file loads, such as a module that nixpkgs lists in
    `module-list.nix`.
    [`ecosystemSrcRefusalOf`](lib-caisson-integrations.md#lib.caisson.integrations.ecosystemSrcRefusalOf)
    returns the refusal message without throwing it.

    # Inputs

    The first argument is an attribute set that names the ecosystem
    and the caller, and says what the integration reads from the
    source. It has these attributes:

    `name` (String; _required_)

    : The integration's name for its ecosystem, such as `"nixos"`.

    `context` (String; _required_)

    : The caller, which the messages name, such as `"caisson.nixos"`.

    `argument` (Null | String; default `"ecosystemSrc"`)

    : The configuration argument that selects the source, such as
      `"microvmSrc"`, which the messages and the account name. It is
      null when no configuration argument selects the source.

    `holds` ([String | [String]]; _required_)

    : The files the source must contain. Each is a path relative to the source
      root, such as `"nixos/lib/eval-config.nix"`. An entry that is a
      list of paths is satisfied by any one of them.

    `publishes` ([[String]]; default `[ ]`)

    : The attributes the source publishes. Each is a list of names,
      such as `[ "lib" "makeHive" ]` for `lib.makeHive` in a colmena
      flake.

    The second argument is an attribute set with these attributes:

    `explicit` (Null | (AttrSet -> a); default `null`)

    : The configuration's selection, the value of the argument that
      `argument` names.

    `manifest` (AttrSet; default the library's manifest)

    : The configuration's manifest. The function reads the
      dependencies and the declarations from it.

    # Type

    ```
    resolveEcosystemSrc ::
      {
        name :: String;
        context :: String;
        argument? :: Null | String;
        holds :: [String | [String]];
        publishes? :: [[String]];
      }
      -> {
        explicit? :: Null | (AttrSet -> a);
        manifest? :: AttrSet;
      }
      -> a
    ```

    # Examples

    The nixos integration binds the first argument once, and resolves
    each configuration's source with the second:

    ```nix
    let
      resolveEcosystemSrc = final.caisson.integrations.resolveEcosystemSrc {
        name = "nixos";
        context = "caisson.nixos";
        holds = [
          "nixos/lib/default.nix"
          "nixos/lib/eval-config.nix"
          "nixos/modules/module-list.nix"
        ];
      };
    in
    resolveEcosystemSrc {
      explicit = args.ecosystemSrc or null;
      inherit manifest;
    }
    ```
  */
  resolveEcosystemSrc =
    ecosystem: args:
    let
      refusal = ecosystemSrcRefusalOf ecosystem args;
    in
    if refusal == null then resolvedEcosystemSrc ecosystem args else throw refusal;

  /**
    The message that refuses the source that
    [`resolveEcosystemSrc`](lib-caisson-integrations.md#lib.caisson.integrations.resolveEcosystemSrc)
    resolves from the same arguments, or null for a source that contains
    and publishes everything listed.

    A selection that is not a function is refused before any source is
    resolved. The function throws when
    `resolveEcosystemSrc` finds no source. `ecosystemAccountOf` called
    with `holds` returns the refusal as `refusal` beside the account. A
    configuration whose `evaluate` returns such an account under
    `ecosystems` is refused whole when the refusal is not null. The
    configuration's value, outputs, and checks fail with the refusal.
    It has no nested configurations and no exports. A NixOS module that
    reads a source imports `lib.caisson.integrations.refusalModule`
    with the refusal in place of the source modules. That module
    refuses the NixOS configuration that imports it.

    # Inputs

    The arguments are those of `resolveEcosystemSrc`. The first
    argument is an attribute set with these attributes:

    `name` (String; _required_)

    : The integration's name for its ecosystem, such as `"nixos"`.

    `context` (String; _required_)

    : The caller, which the messages name, such as `"caisson.nixos"`.

    `argument` (Null | String; default `"ecosystemSrc"`)

    : The configuration argument that selects the source, which the
      messages name. It is null when no configuration argument selects
      the source.

    `holds` ([String | [String]]; _required_)

    : The files the source must contain. Each is a path relative to the source
      root. An entry that is a list of paths is satisfied by any one of
      them.

    `publishes` ([[String]]; default `[ ]`)

    : The attributes the source publishes. Each is a list of names.

    The second argument is an attribute set with these attributes:

    `explicit` (Null | (AttrSet -> a); default `null`)

    : The configuration's selection, the value of the argument that
      `argument` names.

    `manifest` (AttrSet; default the library's manifest)

    : The configuration's manifest. The function reads the
      dependencies and the declarations from it.

    # Type

    ```
    ecosystemSrcRefusalOf ::
      {
        name :: String;
        context :: String;
        argument? :: Null | String;
        holds :: [String | [String]];
        publishes? :: [[String]];
      }
      -> {
        explicit? :: Null | (AttrSet -> a);
        manifest? :: AttrSet;
      }
      -> Null | String
    ```
  */
  ecosystemSrcRefusalOf =
    {
      name,
      context,
      argument ? "ecosystemSrc",
      holds,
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

  /**
    A source when it is a flake, and null for any other source, for an
    evaluator that adds what Nix records about the flake it is called
    from.

    `flakeSourceOf src` is `src` when it is a flake, as Nix hands a
    flake input over and as `pins.flake-compat` makes one. It is null
    for any other source: a path, a `flake = false` input, or a tree
    that another pin system fetched. A flake has its tree's source
    information beside `outPath`: `rev` and `shortRev` for a clean git
    tree, `dirtyRev` and `dirtyShortRev` for a dirty one, and
    `lastModifiedDate`. The nixos and nix-darwin integrations apply
    it to their resolved ecosystem sources, and add what `nixosSystem`
    and `darwinSystem` add from the flake they are called from.

    # Inputs

    `src` (a)

    : A resolved ecosystem source.

    # Type

    ```
    flakeSourceOf :: a -> Null | Flake
    ```

    # Examples

    ```nix
    flakeSourceOf ./nixpkgs
    => null
    ```
  */
  flakeSourceOf = src: if builtins.isAttrs src && (src._type or null) == "flake" then src else null;

  /**
    The record of where a configuration got the source for an
    [ecosystem](../concepts/ecosystem-sources.md), so a reader of its
    manifest can see which pin each part of the stack came from.

    `ecosystemAccountOf` gives the account for the ecosystem
    `ecosystem.name`. It takes the arguments that
    [`resolveEcosystemSrc`](lib-caisson-integrations.md#lib.caisson.integrations.resolveEcosystemSrc)
    takes, and follows the same order:

    - `from` names the declaration that supplied the source. It is the
      record's `argument` (`ecosystemSrc` unless the record names
      another) for the configuration's selection, `defaultEcosystemSrc`
      for the selection in the `mkLib` call, and `dependencies` for the source
      that the flake pins under exactly that name.
    - `source` names that source among the pinned dependencies, where
      `dependencies.<name>.pin` records its revision. It is null where a
      selection builds the value in another way, such as a directory
      inside a source.
    - `refusal` is the refusal message, or null. It is present where
      `ecosystem` has `holds`.

    A selection that returns null, and a `defaultEcosystemSrc` entry
    that is null, supply no source, so `from` names the next place.
    Where no place supplies a source, the function throws the message
    that `resolveEcosystemSrc` throws for a missing source. For
    a selection that is not a function, `from` is the `argument` that
    the record names, and reading `source` throws that selection's
    refusal. The name in `source` is read from the selection applied to
    the sources tagged with their names
    ([`selectedSourceName`](lib-caisson.md#lib.caisson.selectedSourceName)),
    so reading the account forces no source that the selection does not
    read.

    Every configuration manifest records `ecosystems`, an account for
    each part of the stack that the configuration used, keyed as the
    parts are resolved. `nixpkgs-lib` is always there, since every
    evaluation uses the lib. An integration adds the ecosystems it
    resolves, and its `evaluate` returns them as `ecosystems`. A package
    config records `nixpkgs-lib` and `nixpkgs`. Its `nixpkgs` entry also
    has `libraries`: the names in the package set's `lib` that come
    from its source. They are the libraries there,
    their tables, and the functions from them that nixpkgs publishes
    directly under `lib`.

    # Inputs

    `ecosystem` (AttrSet)

    : The ecosystem, as `resolveEcosystemSrc` takes it. It has `name` and
      `context`, and may have `argument`, `holds`, and `publishes`. An
      ecosystem with `holds` has no other attributes, since the
      function passes it to `ecosystemSrcRefusalOf`.

    The second argument is an attribute set with these attributes:

    `explicit` (Null | (AttrSet -> a); default `null`)

    : The configuration's selection.

    `manifest` (Manifest; default the library's manifest)

    : The manifest whose `dependencies` the selection chooses from.

    # Type

    ```
    ecosystemAccountOf ::
      {
        name :: String;
        context :: String;
        ...
      }
      -> {
        explicit? :: Null | (AttrSet -> a);
        manifest? :: Manifest;
      }
      -> {
        from :: String;
        source :: Null | String;
        refusal? :: Null | String;
      }
    ```

    # Examples

    ```nix
    ecosystemAccountOf ecosystem selection
    => {
      from = "ecosystemSrc";
      source = "nixpkgs";
      refusal = null;
    }
    ```

    The `ecosystems` of a NixOS configuration that selects its module
    collection, in a flake whose input `nixpkgs-lib` follows its
    `nixpkgs` input:

    ```nix
    {
      nixpkgs-lib = {
        from = "dependencies";
        source = "nixpkgs-lib";
      };
      nixos = {
        from = "ecosystemSrc";
        source = "nixpkgs";
      };
    }
    ```
  */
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
      # A selection that returns null and a null default give no
      # source, as in `resolve`. A selection that is not a function
      # keeps the selection place, and reading its `source` throws the
      # refusal.
      account =
        if
          explicit != null
          && (!builtins.isFunction explicit || selectedEcosystemSrc ecosystem manifest explicit != null)
        then
          {
            from = argumentOf ecosystem;
            source = final.caisson-core.selectedSourceName {
              inherit dependencies;
              selection = dependencies: selectedEcosystemSrc ecosystem { inherit dependencies; } explicit;
            };
          }
        else if ((manifest.defaultEcosystemSrc or { }).${name} or null) != null then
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

  /**
    A stand-in for an ecosystem's module list, in the `modules`
    that an integration's `evaluate` returns.

    [`mkModuleConfiguration`](lib-caisson-integrations.md#lib.caisson.integrations.mkModuleConfiguration)
    records a `declaration` event in the manifest history for each
    element of `modules`. Where the evaluator receives the ecosystem
    module list, the list contains an `ecosystemUnit` in place of those
    modules, so the module list is a single event. The nixos
    integration records the unit in the example before the modules that
    the composition adds, because eval-config adds its module list
    first.

    # Inputs

    Takes an attribute set with these attributes:

    `key` (String; _required_)

    : The ecosystem, such as `"nixos"`.

    `project` (String; _required_)

    : The source, such as `"nixpkgs"`.

    `file` (Null | String; _required_)

    : The file that contains the list, inside the source, or null when
      the list has no single file.

    # Type

    ```
    ecosystemUnit ::
      { key :: String; project :: String; file :: Null | String; }
      -> Unit
    ```

    # Examples

    ```nix
    ecosystemUnit {
      key = "nixos";
      project = "nixpkgs";
      file = "nixos/modules/module-list.nix";
    }
    ```
  */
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

  /**
    The `modules` that an integration returns for its `declaration`
    events, when the list it hands the evaluator names ecosystem
    modules by their files.

    `inEcosystem { name, src } modules` replaces each module in
    `modules` that is a path or a string inside the source `src` with
    an [`ecosystemUnit`](lib-caisson-integrations.md#lib.caisson.integrations.ecosystemUnit)
    of the source `name`, keyed by that name, with its file inside the
    source. It keeps every other module as it is.

    # Inputs

    The first argument is an attribute set with these attributes:

    `name` (String; _required_)

    : The name of the source, which is the key and the project of each
      unit.

    `src` (Path; _required_)

    : The source tree.

    The second argument is a list:

    `modules`

    : The list that the integration hands the evaluator.

    # Type

    ```
    inEcosystem :: { name :: String; src :: Path; } -> [Module] -> [Module | Unit]
    ```

    # Examples

    ```nix
    inEcosystem {
      name = "nixpkgs";
      src = nixpkgs;
    } [
      "${nixpkgs}/nixos/modules/misc/nixpkgs.nix"
      ./host.nix
    ]
    => [
      (ecosystemUnit {
        key = "nixpkgs";
        project = "nixpkgs";
        file = "nixos/modules/misc/nixpkgs.nix";
      })
      ./host.nix
    ]
    ```
  */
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
