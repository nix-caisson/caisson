# SPDX-License-Identifier: MIT
#
# What a configuration exports and what a caisson top publishes: the
# exports of a configuration, the entries exported to a caisson top,
# their names, the outputs and the export record, and the value of a
# caisson top.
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
  # How a configuration is published: the export its manifest
  # records in `exportsTo`, as a list of one export, empty for a
  # configuration that is not published under a name (structural,
  # flake-parts) and for one that the export's `only` does not hold
  # true for. The entry of a deferred configuration
  # (`caisson-core.deferChild`) is published in the same way, from
  # the `exportsTo` its `record` holds: `value` and `only` receive
  # the entry, which holds its name, type, class and parent.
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
  # The entry also carries what the export record of the caisson top holds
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
              if hasInfix "/" named.value then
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

  # What `caisson.exported.<integration>` selects of the
  # configurations a configuration declares under
  # `caisson.children.<integration>`, by the name each is
  # exported under. `option` is the option `caisson.exported.<integration>`, `manifest`
  # the manifest of the configuration that declares it, and
  # `configurations` the value of `caisson.children.<integration>`.
  # Each definition of the selector is applied to the configurations
  # and must return an attribute set whose values are among them: a
  # manifest, a deferred entry, or the evaluation results by system
  # of a configuration declared there. Anything else is refused,
  # with the option, the configuration that declares it, the file
  # of the definition, the name, and what the selector returned.
  # The names of the selected configurations are part of the output
  # names, so the refusal fails every output of the caisson top.
  exportedSelectionOf =
    {
      integration,
      manifest,
      option,
      configurations,
    }:
    let
      selector = "`caisson.exported.${integration}`";
      declaring = "the ${manifest.type} configuration ${
        if manifest ? name then "`${toString manifest.name}`" else "at the caisson top"
      }";
      declared = "`caisson.children.${integration}`";
      isEvaluations =
        value:
        builtins.isAttrs value && !(value ? _type) && builtins.all isManifest (builtins.attrValues value);
      # The name a configuration is declared under, read from what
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
      # caisson top for a manifest, that path for each evaluation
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
      # Where a configuration is nested, from the caisson top.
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

  # The entries a configuration exports to its parent for the
  # configurations nested in it: for each, its manifest, the
  # integration it is declared under, the upstream mapping of that
  # integration, the value published, and its path from here, a list of
  # `{ type, name }` segments. An evaluation result of a configuration
  # evaluated per system has its system above its name on the
  # path. `selected`
  # is what each integration's `exported` selected, by integration
  # and then name, each value a manifest or the evaluation results of a
  # configuration by system. A configuration whose manifest
  # records `exportsTo` is an entry, made here, where the name it
  # is exported under is known, from what the manifest records;
  # and every configuration contributes the entries it exports
  # in turn, with its segments in front. An entry carries all a
  # caisson top needs to publish it.
  #
  # `levels` is what this configuration adds, by integration, to
  # the entries of the configurations of that integration it passes
  # up, nested configurations included: `notes`, its `exportNote` as a list,
  # and `code`, the positions of the definitions of its `exported`.
  # The segments of `namePath` carry the attribute names of the
  # configurations, which a parent's `exported` may have
  # changed on `path`.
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

  # What a caisson top publishes of the entries exported to it, by
  # the integration each entry is declared under and then name, in
  # the output `configurations`: `configurations.<integration>.<name>`,
  # each value one evaluation result. The caisson top reads nothing
  # but the entries. Within an integration the names come from
  # `caisson-core.elide` over the paths: a name that is alone stays
  # bare, and names that collide gain the segments that tell them
  # apart, systems included. Entries that still share a name are
  # refused, with their paths.
  #
  # The compatibility outputs, those named as the upstream tools of
  # an integration read them (`nixosConfigurations`), are derived
  # from `configurations`: each entry whose `exportsTo` gives an
  # `upstream` mapping is published in the output attribute set
  # `upstream.attrset`, and the value there is its value in
  # `configurations`. Within an attribute set the names come from
  # the paths of its entries as above, so an attribute set that
  # holds the entries of one integration names them as
  # `configurations.<integration>` does.
  #
  # An output whose mapping says `single` (`colmenaHive`) holds a
  # single value, the value of its one entry. A second entry for
  # that output is refused, since the output has no names to hold it
  # under.
  #
  # An output whose mapping says `bySystem` is keyed by the system of
  # each evaluation result first, as flakes key `packages` and
  # `formatter`: `<attrset>.<system>`, holding the entries evaluated
  # for that system, or the single value there. The entries are
  # named by the rules above over their paths without the systems on
  # them, from the entries of every system together, so an entry has
  # the same name under each system.
  publish = entries: publicationOf (entry: entry.value) (_path: value: value) entries;

  # The checks over the root of a caisson top for `system`, by name,
  # which the caisson top declares beside `registries`. `entries`
  # are the configurations the caisson top publishes, and `root` is
  # its root (`mkLib`'s `root`). A single output whose upstream
  # mapping gives `rootChecks` (`formatter`) has the checks that
  # function returns for the configuration the output takes. The
  # function receives `{ manifest, value, root, system }` and returns
  # checks by name, each `{ derivation; category; description; }`.
  # Where the output refuses its configurations, each of these checks
  # fails with that refusal. A caisson top with no root, or with no
  # configuration for such an output, has none of these checks. The
  # names are read from the first configuration for the output, so
  # they do not depend on the refusal. A name that two outputs give
  # is refused where the names are read, with the check and both
  # outputs.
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

  # The export record of a caisson top, keyed as `publish` keys the
  # outputs. For each name in `configurations`: `from.namePath`, the
  # path from the caisson top to the manifest of the configuration by
  # the names declared, which is its address under the `children` of
  # the manifest of the caisson top; `notes`, the sentences each side
  # that transformed the configuration on the way up wrote, from the
  # configuration up to the caisson top; and `code`, the positions of
  # that code, the definitions of each `exported` and each
  # integration's `exportsTo`, in the same order. For each name in a
  # compatibility output: `from`, as above, and `derivedFrom`, the
  # path of the value it is derived from, as
  # `[ "configurations" <integration> <name> ]`.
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

  # `of` applied to each of `entries`, keyed as `publish` keys the
  # outputs: `configurations`, by the integration of each entry and
  # then by the name the entry is published under there
  # (`namedByPath`), and the compatibility outputs, by the
  # `upstream.attrset` of each entry, then by system where the
  # mapping says `bySystem`, then by name. A value in a compatibility
  # output is `derive` applied to the path of the value in
  # `configurations` it is derived from and to that value. An output
  # whose mapping says `single` holds that value for its one entry,
  # under each system for an output keyed by system, with no name
  # key. It refuses an output keyed by system where an entry lacks
  # `bySystem` or a system, an output with `single` that holds more
  # than one entry, entries that share a name in one output or in
  # `configurations.<integration>` (`refuseShared`), and an upstream
  # mapping that names the output `configurations`. `publish` is
  # `publicationOf (entry: entry.value) (_path: value: value)`, and
  # `recordOf` applies it to the record of each entry.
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
            which holds every configuration the caisson top publishes, by
            integration and then name. A compatibility output takes another name.
          ''
        else
          configurations;
    };

  # Members paired with the names they are published under, as
  # `{ name, entry }`. Each member has a `path` of `{ type, name }`
  # segments without systems, and the names are
  # `caisson-core.elide` over the paths, written by `displayName`: a
  # name that is alone stays bare, and names that collide gain the
  # segments that tell them apart. For an output keyed by system the
  # members are those of every system, and `elide` runs once over
  # their paths with each path counted once, so a member evaluated
  # for several systems has the same name under each, and its name
  # gains a segment wherever a collision exists on any system.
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

  # What a tool reads from a caisson top that is a configuration
  # evaluated per system, given its evaluation results by system. They
  # are named like anything published, by `caisson-core.elide` over
  # their paths; the caisson top is addressed by the file that returns
  # it, so the name of the caisson top is left out of each. Where that leaves a single
  # evaluation result with no name, the result is its value, the evaluated
  # configuration; otherwise it is the values by what is left of
  # each name.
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

  # What a tool reads from a caisson top that is an nvf, nixvim, or
  # nemacs configuration (`topValue`), each evaluated configuration
  # with the standalone activation of its profile as
  # `activationPackage` and the profile as `profile`
  # (`profileOf`), as those configurations are published where they
  # are nested.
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
