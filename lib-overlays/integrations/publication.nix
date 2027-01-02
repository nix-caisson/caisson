# SPDX-License-Identifier: MIT
#
# What a configuration exports and what a top configuration publishes: the
# exports of a configuration, the entries exported to a top configuration,
# their names, the outputs and the export record, and the value of a
# top configuration.
{
  final,
  closure-lib,
  h,
}:
let
  inherit (h)
    definitionFileOf
    displayName
    entryOf
    exportsOf
    namedByPath
    publicationOf
    refuseShared
    showEntryPath
    showNamePath
    showPath
    topValue
    ;
  inherit (final.caisson-core) isManifest;
  inherit (final.caisson-core.lists)
    unique
    zipListsWith
    init
    last
    ;
  inherit (final.caisson-core.attrsets) genAttrs;
  inherit (final.caisson-core.strings) hasInfix;
in
{
  /**
    How a configuration is published: a list that contains the export
    that its manifest records in `exportsTo`.

    The list is empty when `only` returns false for the manifest. A
    configuration that is not published under a name, such as a
    structural or flake-parts configuration, has none. A list recorded
    as `exportsTo` is refused, since a configuration is published once.
    A deferred configuration's entry
    ([`lib.caisson.deferChild`](lib-caisson.md#lib.caisson.deferChild))
    is published in the same way, from the `exportsTo` in its `record`.
    `value` and `only` receive the entry, which has its name, type,
    class, and parent.

    # Inputs

    `manifest`

    : The configuration's manifest, or a deferred entry.

    # Type

    ```
    exportsOf :: Manifest -> [AttrSet]
    ```
  */
  exportsOf =
    manifest:
    let
      exportsTo = manifest.exportsTo or null;
    in
    if exportsTo == null then
      [ ]
    else if builtins.isList exportsTo then
      throw ''
        The ${manifest.type or "unknown"} configuration records a list as its
        `exportsTo`. A configuration is published once, under
        `configurations.<integration>.<name>`, so `exportsTo` is a single
        export, whose `upstream` says which compatibility output holds it.
      ''
    else if (exportsTo.only or (_: true)) manifest then
      [ exportsTo ]
    else
      [ ];

  # The entry of a configuration that is exported under `prefix`,
  # whose last segment holds the integration it is declared under
  # and the name it is exported under: that integration, the value
  # its `exportsTo` gives and the upstream mapping its `exportsTo`
  # gives (`upstream`, null where it gives none), and its path, on
  # which the name its `exportsTo` gives, where it gives one, stands
  # in place of that name.
  #
  # The entry also carries what the export record of the top configuration holds
  # for it (`recordOf`): `namePath`, its path by the attribute names
  # of the configurations, which is its address under
  # the `children` of the manifests from here; `notes`, the
  # sentence `exportsTo` writes for the name it gives, when it
  # writes a sentence, and then the notes of `level`; and `code`,
  # the positions of what transformed it, those of `level` and then
  # the position of `exportsTo`. `level` is what the configuration
  # that holds this configuration adds for the integration of this
  # configuration: its `exportNote`, as a list, and the files that
  # define its `exported`.
  entryOf =
    level: declared: prefix: manifest: exportsTo:
    let
      leaf = last prefix;
      named =
        if exportsTo ? name then
          exportsTo.name {
            inherit (leaf) name;
            inherit manifest;
          }
        else
          { value = leaf.name; };
    in
    {
      inherit manifest;
      integration = leaf.type;
      upstream = exportsTo.upstream or null;
      system = manifest.system or null;
      value = exportsTo.value manifest;
      path = init prefix ++ [
        (
          leaf
          // {
            name =
              if named.value == "" then
                throw ''
                  configurations.${leaf.type}: the configuration at ${showPath prefix} is
                  named ``, and a published name may not be empty.
                ''
              else if hasInfix "/" named.value then
                throw ''
                  configurations.${leaf.type}: the configuration at ${showPath prefix} is
                  named `${named.value}`, and a published name may not contain
                  `/`, which separates the parts of a name.
                ''
              else
                named.value;
          }
        )
      ];
      namePath = declared;
      notes = (if named ? description then [ named.description ] else [ ]) ++ level.notes;
      code =
        level.code
        ++ (if (manifest.exportsToPosition or null) == null then [ ] else [ manifest.exportsToPosition ]);
    }
    // (if named ? description then { inherit (named) description; } else { });

  /**
    Applies a configuration's `caisson.exported.<integration>` selector
    and checks what it returns. The caisson `core` module uses it.

    The result is the option's value applied to `configurations`: the
    selected configurations, by the name each is exported under. Each
    definition of the selector must return an attribute set whose
    values are among `configurations`. A value is a manifest, a
    deferred entry, or the evaluation results by system of a
    configuration declared there. A configuration of the same name from
    another integration, or nested elsewhere, is not among them.

    Anything else is refused. The message names the option, the
    configuration that declares it, the definition's file, the name,
    and what the selector returned. The selected configurations' names
    are part of the output names, so the refusal fails every output of
    the top configuration.

    # Inputs

    Takes an attribute set with these attributes:

    `integration` (String; _required_)

    : The integration whose configurations the selector selects.

    `manifest` (Manifest; _required_)

    : The manifest of the configuration that declares the option.

    `option` (AttrSet; _required_)

    : The option `caisson.exported.<integration>`.

    `configurations` (AttrSet; _required_)

    : The value of `caisson.children.<integration>`.

    # Type

    ```
    exportedSelectionOf ::
      {
        integration :: String;
        manifest :: Manifest;
        option :: AttrSet;
        configurations :: AttrSet;
      }
      -> AttrSet
    ```
  */
  exportedSelectionOf =
    {
      integration,
      manifest,
      option,
      configurations,
    }:
    let
      selector = "`caisson.exported.${integration}`";
      declaring = "the ${manifest.type} ${
        if final.caisson.integrations.isCaissonTop manifest then "top " else ""
      }configuration${if manifest ? name then " `${toString manifest.name}`" else ""}";
      declared = "`caisson.children.${integration}`";
      isEvaluations =
        value:
        builtins.isAttrs value && !(value ? _type) && builtins.all isManifest (builtins.attrValues value);
      # The name a configuration is declared under, taken from what
      # the option `caisson.children.<integration>` finalized it into, or null for a
      # value that is not a configuration. The evaluation results of
      # a configuration with no system in force are empty and carry
      # no name.
      nameOf =
        value:
        if isManifest value || final.caisson-core.isDeferred value then
          value.name or null
        else if isEvaluations value then
          let
            names = final.unique (
              builtins.map (evaluation: evaluation.name or null) (builtins.attrValues value)
            );
          in
          if names == [ ] then
            ""
          else if builtins.length names == 1 then
            builtins.head names
          else
            null
        else
          null;
      # What tells a configuration apart from another configuration
      # of the same name: the types and names on its path from the
      # top configuration for a manifest, that path for each evaluation
      # result of the evaluation results by system, and the type,
      # the name, and the path of the parent for a deferred entry.
      identityOf =
        value:
        if isManifest value then
          final.caisson-core.namePathOf value
        else if final.caisson-core.isDeferred value then
          {
            inherit (value) type name;
            parent = final.caisson-core.namePathOf value.parent;
          }
        else
          builtins.mapAttrs (_: final.caisson-core.namePathOf) value;
      # A value is declared when it is the configuration declared
      # under its name. A configuration of another integration, or
      # one nested elsewhere, with the same name is not. The empty
      # evaluation results by system of a configuration with no
      # system in force carry no name, and an empty attribute set
      # is declared where such a configuration is declared.
      isDeclared =
        value:
        let
          name = nameOf value;
        in
        if isEvaluations value && value == { } then
          builtins.any (configuration: isEvaluations configuration && configuration == { }) (
            builtins.attrValues configurations
          )
        else
          name != null
          && name != ""
          && configurations ? ${name}
          && identityOf value == identityOf configurations.${name};
      # Where a configuration is nested, from the top configuration.
      pathOf =
        value:
        showNamePath (
          if final.caisson-core.isDeferred value then
            final.caisson-core.namePathOf value.parent
            ++ [
              {
                inherit (value) type name;
              }
            ]
          else
            final.caisson-core.namePathOf value
        );
      # The systems of the evaluation results by system `value` that
      # are evaluation results of the configuration declared as
      # `name`, and the evaluation results of the others.
      systemsOf =
        name: value:
        let
          own = configurations.${name};
          isOwn =
            system:
            isEvaluations own
            && own ? ${system}
            && final.caisson-core.namePathOf value.${system} == final.caisson-core.namePathOf own.${system};
        in
        final.partition isOwn (builtins.attrNames value);
      describe =
        value:
        let
          type = builtins.typeOf value;
          scalar = text: "${text} (${builtins.toJSON value})";
        in
        if type == "int" then
          scalar "an integer"
        else if type == "float" then
          scalar "a float"
        else if type == "bool" then
          scalar "a Boolean"
        else if type == "string" then
          scalar "a string"
        else if type == "null" then
          "null"
        else if type == "path" then
          "the path ${toString value}"
        else if type == "list" then
          "a list"
        else if type == "lambda" || value ? __functor then
          "a function"
        else if isManifest value || final.caisson-core.isDeferred value then
          let
            name = value.name or null;
            type = value.type or "unknown";
          in
          if type == integration && name != null && configurations ? ${name} then
            "the ${type} configuration `${toString name}` nested at ${pathOf value}, not the configuration declared as `${toString name}` in ${declared}"
          else
            "the ${type} configuration `${
              toString (value.name or "(unnamed)")
            }`, which is not declared in ${declared}"
        else if isEvaluations value then
          let
            name = nameOf value;
            types = builtins.concatStringsSep " and " (
              final.unique (builtins.map (evaluation: evaluation.type or "unknown") (builtins.attrValues value))
            );
            systems = systemsOf name value;
            own = configurations.${name};
          in
          if value == { } then
            "an empty attribute set, which is not one of the configurations declared in ${declared}"
          else if name == null then
            "the evaluation results by system of more than one configuration"
          else if types == integration && configurations ? ${name} && systems.wrong == [ ] then
            "a part of the ${types} configuration declared as `${toString name}` in ${declared}, its evaluation results for ${builtins.concatStringsSep ", " systems.right} of its systems ${builtins.concatStringsSep ", " (builtins.attrNames own)}"
          else if types == integration && configurations ? ${name} then
            let
              system = builtins.head systems.wrong;
            in
            "the evaluation results by system of the ${types} configuration `${toString name}` whose result for ${system} is nested at ${pathOf value.${system}}, not the configuration declared as `${toString name}` in ${declared}"
          else
            "the evaluation results by system of the ${types} configuration `${toString name}`, which is not declared in ${declared}"
        else
          "an attribute set that is not a configuration";
      check =
        definition:
        let
          result = definition.value configurations;
          where = "${selector} of ${declaring}, defined in ${definitionFileOf definition.file},";
          refused = builtins.filter (name: !(isDeclared result.${name})) (builtins.attrNames result);
          first = builtins.head refused;
        in
        if !(builtins.isAttrs result) then
          throw ''
            ${where}
            returns ${describe result}, where an attribute set of configurations
            is expected. The selector receives ${declared} and returns the
            configurations to export, by the name each is exported under.
          ''
        else if refused != [ ] then
          throw ''
            ${where}
            returns `${first}` as ${describe result.${first}}, where one of the
            configurations of ${declared} is expected. Each value the selector
            returns is a configuration it receives, under the name it is
            exported under.
          ''
        else
          true;
    in
    if builtins.all check option.definitionsWithLocations then option.value configurations else { };

  /**
    The entries that a configuration exports to its parent for the
    configurations nested in it.

    The functions in this file name and publish the
    configurations in a flake, such as each NixOS configuration under
    `configurations.nixos` and `nixosConfigurations`, and record where
    each published name came from.

    `entriesOf levels selected` gives an entry for each configuration
    nested in that configuration, at any depth, whose manifest records
    `exportsTo`. Every configuration contributes the entries it exports
    in turn, with its segments in front. The entry is made by the
    configuration that passes a child up, since that configuration
    declares the child under an attribute name, such as `laptop` in
    `caisson.children.nixos.laptop`. The caisson core module defines
    `caisson.exports.configurations` with `entriesOf`.

    An entry has everything a top configuration needs to publish it:

    - `manifest`, `value`, and `system`. `value` is what
      `exportsTo`'s `value` function returns for the manifest;
    - `integration`, the integration the child is declared under, and
      `upstream`, its upstream mapping (`exportsTo.upstream`, null when
      the integration gives none);
    - `path`, the path from that configuration to the child, a list of
      `{ type, name }` segments. The structural and flake-parts
      configurations between them, and the systems, are segments of
      the path. An evaluation result of a configuration evaluated per
      system has its system above its name. When the integration
      defines `exportsTo.name`, the last segment is the name that it
      returns. A name that is empty or contains `/` is refused.
    - `namePath`, the same path by the configurations' attribute
      names, before any `caisson.exported.<integration>`
      renamed them;
    - `notes` and `code`, which
      [`recordOf`](lib-caisson-integrations.md#lib.caisson.integrations.recordOf)
      records.

    # Inputs

    `levels`

    : What the configuration adds to the entries it passes up, by
      integration, nested configurations included. `notes` is its
      `caisson.exportNote.<integration>`, as a list. `code` is the
      positions of its `caisson.exported.<integration>` definitions.
      A selector left at its default
      adds no position.

    `selected`

    : What each `caisson.exported.<integration>` selector selected, by
      integration and then name. Each value is a manifest, a deferred
      entry, or the evaluation results of a configuration by system.

    # Type

    ```
    entriesOf :: AttrSet -> AttrSet -> [AttrSet]
    ```

    Each entry has this shape:

    ```
    {
      path :: [{ type :: String; name :: String; }];
      namePath :: [{ type :: String; name :: String; }];
      notes :: [String];
      code :: [AttrSet];
      manifest :: Manifest;
      integration :: String;
      upstream :: Null | AttrSet;
      system :: Null | String;
      value :: a;
      description? :: String;
    }
    ```
  */
  entriesOf =
    levels: selected:
    builtins.concatMap (
      integration:
      builtins.concatMap (
        name:
        let
          finalized = selected.${integration}.${name};
          level =
            levels.${integration} or {
              notes = [ ];
              code = [ ];
            };
          segmentOf = name: {
            type = integration;
            inherit name;
          };
          systemSegment = system: {
            type = "system";
            name = system;
          };
          evaluations =
            if isManifest finalized || final.caisson-core.isDeferred finalized then
              [
                {
                  prefix = [ (segmentOf name) ];
                  declared = [ (segmentOf finalized.name) ];
                  manifest = finalized;
                }
              ]
            else
              builtins.map (system: {
                prefix = [
                  (systemSegment system)
                  (segmentOf name)
                ];
                declared = [
                  (systemSegment system)
                  (segmentOf finalized.${system}.name)
                ];
                manifest = finalized.${system};
              }) (builtins.attrNames finalized);
        in
        builtins.concatMap (
          {
            prefix,
            declared,
            manifest,
          }:
          builtins.map (entryOf level declared prefix manifest) (exportsOf manifest)
          # The entry of a deferred child is published as its
          # `exportsTo` says, and none of its child configurations is
          # evaluated at flake time, so it exports nothing else to its
          # parent.
          ++ (
            if final.caisson-core.isDeferred manifest then
              [ ]
            else
              builtins.map (
                entry:
                entry
                // {
                  path = prefix ++ entry.path;
                  namePath = declared ++ entry.namePath;
                  notes = entry.notes ++ level.notes;
                  code = entry.code ++ level.code;
                }
              ) (manifest.outputs.exports.configurations or [ ])
          )
        ) evaluations
      ) (builtins.attrNames selected.${integration})
    ) (builtins.attrNames selected);

  /**
    What a top configuration publishes of the entries exported to it.

    `publish` groups the entries by the integration named in each
    entry. It computes the names in each group with
    [`lib.caisson.elide`](lib-caisson.md#lib.caisson.elide) over the
    paths, and returns the values as
    `configurations.<integration>.<name>`, each value one evaluation
    result. A name that is alone stays bare, and names that collide
    gain the segments that tell them apart, systems included. Entries
    that share a name after that are refused, with their paths. The
    top configuration forces nothing but the entries.

    It then derives the compatibility outputs, those named as an
    integration's upstream tools look them up, such as
    `nixosConfigurations`, from `configurations`. It groups the entries
    that have an upstream mapping by the mapping's `attrset`, names
    them in the same way, and gives each name the value it has in
    `configurations`. An attribute set that contains the entries of a
    single integration therefore has the same names as
    `configurations.<integration>`.

    - An output whose mapping says `single`, such as `colmenaHive`, is
      a single value: the value of its entry. A second entry for that
      output is refused, since the output has no names to put it
      under.
    - An output whose mapping says `bySystem` is keyed first by each
      evaluation result's system, as flakes key `packages` and
      `formatter`: `<attrset>.<system>` contains the entries evaluated
      for that system, or the single value there. The entries are named
      over their paths without the systems, from the entries of every
      system together, so an entry has the same name under each system.

    The flake-parts top configuration writes the result into the flake
    outputs, and the structural top configuration writes it into what it
    returns. `publish` is
    [`publicationOf`](lib-caisson-integrations.md#lib.caisson.integrations.publicationOf)
    `(entry: entry.value) (_path: value: value)`.

    # Inputs

    `entries`

    : The entries exported to the top configuration, as
      [`entriesOf`](lib-caisson-integrations.md#lib.caisson.integrations.entriesOf)
      gives them.

    # Type

    ```
    publish :: [AttrSet] -> AttrSet
    ```
  */
  publish = entries: publicationOf (entry: entry.value) (_path: value: value) entries;

  /**
    The checks with which a top configuration checks its root, by name.

    The checks come from the upstream mappings that give `rootChecks`
    (see
    [`mkModuleConfiguration`](lib-caisson-integrations.md#lib.caisson.integrations.mkModuleConfiguration)).
    The top configuration declares them beside its `registries` check, so
    they are gathered into `checks.<system>` and listed in the check
    record.

    Each compatibility output whose mapping gives `rootChecks` adds the
    checks that `rootChecks` returns. For an output whose mapping says
    `bySystem`, only the entries evaluated for `system` count.
    `rootChecks` receives `{ manifest, value, root, system }`, with the
    first such entry's manifest and value. It returns checks by name,
    each `{ derivation; category; description; }`. The check names are
    taken from that call, so they do not depend on whether the output
    refuses its entries. Each check's derivation fails with the
    output's refusal when the output takes more than one
    configuration. A check's `code` is the position of `rootChecks` in
    the mapping, followed by the entry's `code`.

    The result is empty when `root` is null, and when no entry's
    mapping gives `rootChecks`. Among the integrations caisson
    provides, only treefmt-nix gives `rootChecks`. Its mapping for
    `formatter` gives the `treefmt` check.

    A mapping that gives `rootChecks` without `single = true` is
    refused. The message names the output attribute set and says to
    give `single = true` or to leave out `rootChecks`. A check name
    that two outputs' `rootChecks` give is refused where the names are
    evaluated. The message names the check and both outputs, and
    says to rename the check in one of them. A check over the root
    named `registries`, or named as a default check of the
    integration of the top configuration, is refused too.

    # Inputs

    Takes an attribute set with these attributes:

    `entries` ([AttrSet]; _required_)

    : The entries that the top configuration publishes, its
      `caisson.exports.configurations`.

    `system` (String; _required_)

    : The system to give the checks for.

    `root` (Null | AttrSet; _required_)

    : The `root` given to `lib.caisson.mkLib`.

    # Type

    ```
    rootChecksOf ::
      { entries :: [AttrSet]; system :: String; root :: Null | AttrSet; }
      -> AttrSet
    ```
  */
  rootChecksOf =
    {
      entries,
      system,
      root,
    }:
    let
      published = h.publish entries;
      bySystem = entry: entry.upstream.bySystem or false;
      holding = builtins.filter (
        entry:
        entry.upstream != null
        && (entry.upstream.rootChecks or null) != null
        && (!bySystem entry || entry.system == system)
      ) entries;
      checksFor =
        attrset:
        let
          members = builtins.filter (entry: entry.upstream.attrset == attrset) holding;
          first = builtins.head members;
          output = if bySystem first then published.${attrset}.${system} else published.${attrset};
          position = h.positionOf (builtins.unsafeGetAttrPos "rootChecks" first.upstream);
          declared = first.upstream.rootChecks {
            inherit (first) manifest value;
            inherit root system;
          };
        in
        if !(first.upstream.single or false) then
          throw ''
            ${attrset}: the upstream mapping gives `rootChecks`, which only an output
            that holds a single value gives. Give `single = true`, or leave out `rootChecks`.
          ''
        else
          builtins.mapAttrs (
            _: check:
            check
            // {
              derivation = builtins.seq output check.derivation;
              code = (if position == null then [ ] else [ position ]) ++ first.code;
            }
          ) declared;
      # The checks of each output added to those of the outputs
      # before it, with the output that gives each check (`from`).
      # A name that two outputs give is refused.
      add =
        merged: attrset:
        let
          checks = checksFor attrset;
          shared = builtins.filter (name: merged.checks ? ${name}) (builtins.attrNames checks);
          name = builtins.head shared;
        in
        if shared != [ ] then
          throw ''
            checks.${system}: the check `${name}` over the root is given by the upstream
            mappings of both `${merged.from.${name}}` and `${attrset}`. Rename the check in
            the `rootChecks` of one of them.
          ''
        else
          {
            checks = merged.checks // checks;
            from = merged.from // builtins.mapAttrs (_: _: attrset) checks;
          };
    in
    if root == null then
      { }
    else
      (builtins.foldl' add {
        checks = { };
        from = { };
      } (unique (builtins.map (entry: entry.upstream.attrset) holding))).checks;

  /**
    A top configuration's export record for the entries exported to it,
    keyed as
    [`publish`](lib-caisson-integrations.md#lib.caisson.integrations.publish)
    keys the values.

    For each name in `configurations`, the record has these fields:

    - `from.namePath` is the path from the top configuration to the
      configuration, by attribute names, before any
      `caisson.exported.<integration>` renamed them. So it addresses
      the configuration manifest under `children` in the top configuration
      manifest.
    - `notes` lists the sentence that `exportsTo.name` in the
      integration wrote, when it wrote one, followed by the
      `caisson.exportNote.<integration>` from each configuration that
      the entry passed through.
    - `code` lists the positions of the
      `caisson.exported.<integration>` definitions in each of those
      configurations, in the same order, from the configuration up to
      the top configuration. The position where the integration gives its
      `exportsTo` follows the positions from the exported
      configuration's parent, the first of those configurations.

    For each name in a compatibility output, the record has
    `from.namePath`, as above, and `derivedFrom`, the path of the value
    it is derived from, such as `[ "configurations" "nixos" "laptop" ]`
    for `nixosConfigurations.laptop`. The notes and the code are on the
    entry under `configurations`. The flake-parts and structural
    top configurations publish their manifest as `caisson.manifest`, with the
    record as `exportRecord`.

    A position is `{ project; file; line; }`, with the line number in
    `line`. A file inside a source in the Nix store is written relative
    to that source, such as `configs/flake-parts/proj/default.nix`.
    `project` names the project whose source contains the file, as
    [`projectOfFile`](lib-caisson-integrations.md#lib.caisson.integrations.projectOfFile)
    names it from the library manifest: `caisson` for a file of caisson
    that the library lists under that name, and the library's `name`
    for a file under its `root`. `project` is null for a file that is
    in no source the library records. Every position that caisson
    records in a manifest has this shape: the `code` of an export
    record entry, of a check, of a check category, and of a check
    stage, the positions in `childrenCode`, `exportsToPosition`, the
    `position` in `moduleImports` and in `evaluatorArgs`, and the
    `position` of an `upgrade`.

    For a `caisson.exported.<integration>` selector, the position names
    the file that contains its definition. The module system records a
    module imported from a directory under the directory, and the
    position names the `default.nix` in that directory, the file Nix
    imports. The module system records the file that contains each
    definition of an option and not the attribute set the definition
    is written in. Nix gives the position of an attribute only from the
    attribute set that contains it, through `builtins.unsafeGetAttrPos`,
    and has no builtin that gives the position of a function. A
    selector is a function, so its position has a null `line`.

    # Inputs

    `entries`

    : The entries exported to the top configuration.

    # Type

    ```
    recordOf :: [AttrSet] -> AttrSet
    ```

    Each entry of the record has one of these shapes:

    ```
    {
      from :: { namePath :: [{ type :: String; name :: String; }]; };
      notes :: [String];
      code :: [{ project :: Null | String; file :: String; line :: Null | Int; }];
    }
    {
      from :: { namePath :: [{ type :: String; name :: String; }]; };
      derivedFrom :: [String];
    }
    ```
  */
  recordOf =
    entries:
    publicationOf
      (entry: {
        from.namePath = entry.namePath;
        inherit (entry) notes code;
      })
      (path: record: {
        inherit (record) from;
        derivedFrom = path;
      })
      entries;

  /**
    Applies a function to each entry and keys the results as
    [`publish`](lib-caisson-integrations.md#lib.caisson.integrations.publish)
    keys the values.

    `publicationOf`,
    [`namedByPath`](lib-caisson-integrations.md#lib.caisson.integrations.namedByPath),
    and
    [`exportsOf`](lib-caisson-integrations.md#lib.caisson.integrations.exportsOf)
    are the parts of `publish` and
    [`recordOf`](lib-caisson-integrations.md#lib.caisson.integrations.recordOf),
    for an integration or a tool that publishes or records entries in
    another way.

    In `configurations`, the results are keyed by integration and then
    by name (`namedByPath`). In a compatibility output, they are keyed
    by the mapping's `attrset`, then by system for a mapping that says
    `bySystem`, then by name. The value there is `derive` applied to
    the path of the value in `configurations`, such as
    `[ "configurations" "nixos" "laptop" ]`, and to that value. A
    compatibility output whose mapping says `single` is that value for
    its entry with no name key, under each system for an output keyed
    by system.

    It refuses what `publish` refuses: an output keyed by system with
    an entry that lacks `bySystem` or a system, an output with `single`
    that would get more than one entry, and entries that would share a
    name in one output or in `configurations.<integration>`. It also
    refuses an upstream mapping that names the output
    `configurations`. `publish` is
    `publicationOf (entry: entry.value) (_path: value: value)`, and
    `recordOf` applies `publicationOf` to the record fields of each
    entry.

    # Inputs

    `of`

    : The function applied to each entry.

    `derive`

    : The function that gives a value in a compatibility output, from
      the path of the value in `configurations` and that value.

    `entries`

    : The entries.

    # Type

    ```
    publicationOf ::
      (AttrSet -> a) -> ([String] -> a -> b) -> [AttrSet] -> AttrSet
    ```
  */
  publicationOf =
    of: derive: entries:
    let
      # Each entry with its place in `entries`, which tells it apart
      # from the others.
      indexed = builtins.genList (index: builtins.elemAt entries index // { inherit index; }) (
        builtins.length entries
      );
      integrations = unique (builtins.map (entry: entry.integration) indexed);
      # The entries of each integration paired with their names
      # (`namedByPath`).
      namedIn = genAttrs integrations (
        integration:
        refuseShared "configurations" "configurations.${integration}" (
          namedByPath (builtins.filter (entry: entry.integration == integration) indexed)
        )
      );
      configurations = builtins.mapAttrs (
        _: items:
        builtins.listToAttrs (
          builtins.map (item: {
            inherit (item) name;
            value = of item.entry;
          }) items
        )
      ) namedIn;
      # The name of each entry in `configurations.<integration>`, by
      # integration and then by the place of the entry.
      namesByIndex = builtins.mapAttrs (
        _: items:
        builtins.listToAttrs (
          builtins.map (item: {
            name = toString item.entry.index;
            value = item.name;
          }) items
        )
      ) namedIn;
      # What a compatibility output holds for `entry`: `derive` of
      # its value in `configurations`.
      derivedOf =
        entry:
        let
          name = namesByIndex.${entry.integration}.${toString entry.index};
        in
        derive [
          "configurations"
          entry.integration
          name
        ] configurations.${entry.integration}.${name};
      mapped = builtins.filter (entry: entry.upstream != null) indexed;
      attrsets = unique (builtins.map (entry: entry.upstream.attrset) mapped);
      publishIn =
        attrset:
        let
          members = builtins.filter (entry: entry.upstream.attrset == attrset) mapped;
          keyed = builtins.filter (entry: entry.upstream.bySystem or false) members;
          systems = unique (builtins.map (entry: entry.system) keyed);
          # The entry named by its path without systems. A refusal
          # prints the path with them (`pathWithSystems`).
          withoutSystems =
            entry:
            entry
            // {
              path = builtins.filter (segment: segment.type != "system") entry.path;
              pathWithSystems = entry.path;
            };
        in
        if keyed == [ ] then
          publishMembers attrset (namedByPath members)
        else if builtins.length keyed != builtins.length members || builtins.elem null systems then
          throw ''
            ${attrset}: this output is keyed by system, and these configurations
            would be published there without a system:
            ${builtins.concatStringsSep "\n" (
              builtins.map (entry: "  ${showPath entry.path}") (
                builtins.filter (entry: !(entry.upstream.bySystem or false) || entry.system == null) members
              )
            )}
          ''
        else
          let
            named = namedByPath (builtins.map withoutSystems keyed);
          in
          genAttrs systems (
            system:
            publishMembers "${attrset}.${system}" (builtins.filter (item: item.entry.system == system) named)
          );
      # The output attribute set `attrset` from `items`, its members
      # paired with their names (`namedByPath`).
      publishMembers =
        attrset: items:
        let
          members = builtins.map (item: item.entry) items;
          single = builtins.any (entry: entry.upstream.single or false) members;
        in
        if single then
          if builtins.length members == 1 then
            derivedOf (builtins.head members)
          else
            throw ''
              ${attrset}: this output holds a single value, but these configurations
              would be published there:
              ${builtins.concatStringsSep "\n" (builtins.map (entry: "  ${showEntryPath entry}") members)}
              Export one of them, with ${
                builtins.concatStringsSep " or " (
                  builtins.map (integration: "`caisson.exported.${integration}`") (
                    unique (builtins.map (entry: entry.integration) members)
                  )
                )
              }.
            ''
        else
          builtins.listToAttrs (
            builtins.map (item: {
              inherit (item) name;
              value = derivedOf item.entry;
            }) (refuseShared "configurations" attrset items)
          );
    in
    genAttrs attrsets publishIn
    // {
      configurations =
        if builtins.elem "configurations" attrsets then
          throw ''
            configurations: an upstream mapping names the output `configurations`,
            which holds every configuration the top configuration publishes, by
            integration and then name. A compatibility output takes another name.
          ''
        else
          configurations;
    };

  /**
    Pairs each member with the name it is published under, as
    `{ name, entry }`.

    Each member has a `path` of `{ type; name; }` segments. The names
    are [`lib.caisson.elide`](lib-caisson.md#lib.caisson.elide) over
    the paths, written by
    [`displayName`](lib-caisson-integrations.md#lib.caisson.integrations.displayName).
    A name that is alone stays bare, and names that collide gain the
    segments that tell them apart. `elide` runs once over the paths,
    with each path counted once, so a member that appears with the same
    path more than once gets the same name each time. For an output
    keyed by system the members are those of every system, so a member
    evaluated for several systems has the same name under each.

    # Inputs

    `members`

    : The members, each with a `path`.

    # Type

    ```
    namedByPath ::
      [{ path :: [{ type :: String; name :: String; }]; ... }]
      -> [{ name :: String; entry :: AttrSet; }]
    ```
  */
  namedByPath =
    members:
    let
      keyOf = path: builtins.toJSON path;
      paths = unique (builtins.map (entry: entry.path) members);
      names = builtins.listToAttrs (
        zipListsWith (path: kept: {
          name = keyOf path;
          value = displayName kept;
        }) paths (final.caisson-core.elide paths)
      );
    in
    builtins.map (entry: {
      name = names.${keyOf entry.path};
      inherit entry;
    }) members;

  # `items`, the members of the output attribute set `attrset` paired
  # with their names (`namedByPath`), refused where members still
  # share a name, with their paths; `noun` says what the members are
  # in that error.
  refuseShared =
    noun: attrset: items:
    let
      names = builtins.map (item: item.name) items;
      clashing = builtins.filter (
        name: builtins.length (builtins.filter (other: other == name) names) > 1
      ) (unique names);
    in
    if clashing != [ ] then
      throw ''
        ${attrset}: these ${noun} would be published under the same
        name, `${builtins.head clashing}`:
        ${builtins.concatStringsSep "\n" (
          builtins.map (item: "  ${showEntryPath item.entry}") (
            builtins.filter (item: item.name == builtins.head clashing) items
          )
        )}
      ''
    else
      items;

  /**
    What a tool evaluates of a top configuration that is a configuration
    evaluated per system.

    `topValue` takes the evaluation results by system. They are named
    as anything published is, by
    [`lib.caisson.elide`](lib-caisson.md#lib.caisson.elide) over their
    paths, and the top configuration name is left out of each, because the
    file that returns the top configuration stands for it. A single
    evaluation result is its value, the evaluated configuration. More
    than one give the values by system.

    # Inputs

    `evaluations`

    : The evaluation results of the top configuration, by system.

    # Type

    ```
    topValue :: AttrSet -> a
    ```

    # Examples

    ```nix
    topValue { x86_64-linux = manifest; }
    => manifest.value
    topValue {
      x86_64-linux = manifestA;
      aarch64-linux = manifestB;
    }
    => {
      aarch64-linux = manifestB.value;
      x86_64-linux = manifestA.value;
    }
    ```
  */
  topValue =
    evaluations:
    let
      systems = builtins.attrNames evaluations;
      kept = final.caisson-core.elide (
        builtins.map (system: [
          {
            type = "system";
            name = system;
          }
          {
            inherit (evaluations.${system}) type;
            name = evaluations.${system}.name or "";
          }
        ]) systems
      );
      names = builtins.map (segments: displayName (init segments)) kept;
    in
    if names == [ "" ] then
      evaluations.${builtins.head systems}.value
    else
      builtins.listToAttrs (
        zipListsWith (name: system: {
          inherit name;
          inherit (evaluations.${system}) value;
        }) names systems
      );

  /**
    What a tool evaluates of an nvf, nixvim, or nemacs top configuration.

    It is
    [`topValue`](lib-caisson-integrations.md#lib.caisson.integrations.topValue)
    of the evaluations, where each evaluated configuration has its
    profile's standalone activation as `activationPackage` and the
    profile as `profile`
    ([`profileOf`](lib-caisson-integrations.md#lib.caisson.integrations.profileOf)),
    as those configurations are published where they are nested. The
    nvf, nixvim, and nemacs integrations pass it to
    [`mkIntegration`](lib-caisson-integrations.md#lib.caisson.integrations.mkIntegration)
    as `top`.

    # Inputs

    `evaluations`

    : The evaluation results of the top configuration, by system.

    # Type

    ```
    profileTopValue :: AttrSet -> a
    ```
  */
  profileTopValue =
    evaluations:
    topValue (
      builtins.mapAttrs (
        _: evaluation:
        evaluation
        // {
          value = evaluation.value // {
            activationPackage = evaluation.outputs.standaloneActivationPackage;
            inherit (evaluation.outputs) profile;
          };
        }
      ) evaluations
    );
}
