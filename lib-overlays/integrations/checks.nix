# SPDX-License-Identifier: MIT
#
# The checks of a configuration and of a top configuration: the checks every
# configuration other than a package config gets, the checks gathered
# from the configurations nested in a configuration, the `checks`
# output, and the check record.
{
  final,
  closure-lib,
  h,
}:
let
  inherit (h)
    categoriesUnion
    checkChildrenOf
    checkNodesOf
    checkNodesUnder
    definitionCodeOf
    deferredPathsOf
    gatheredChecksOf
    integrationsDeclaringIn
    namedByPath
    refuseShared
    requiredFeaturesOf
    showCode
    showNamePath
    topChecksOf
    volatileOf
    ;
  inherit (final.caisson-core) isManifest;
  inherit (final.caisson-core.lists)
    unique
    init
    last
    ;
  inherit (final.caisson-core.attrsets)
    genAttrs
    filterAttrs
    ;
in
{
  /**
    The checks that a configuration declares in `caisson.checks`, by
    name, listed even when the configuration misspells an option.

    `checkDeclarationsOf` takes the option `caisson.checks` as `option`
    and its value as `value`. Each declaration has the `derivation`
    (null for an annotation), `category` (null where the entry names
    none), `description`, `enable`, and `top` from the entry. `top` is the test top configuration whose checks
    the entry declares. It also has `code`, the positions where the
    entry is defined
    ([`definitionCodeOf`](lib-caisson-integrations.md#lib.caisson.integrations.definitionCodeOf)).

    The checks are listed from the entry names, from `enable`, from
    whether `top` is null, and, for an entry with a `top`, from the
    names of its test top configuration's checks for the system.
    Listing forces no other field. An entry has `unreadable` set when
    forcing `top` or `enable` throws. That happens, for example, when
    the entry sets a field that does not exist (`enabel`) or a value of
    the wrong type (`enable = "no"`). For such an entry, `derivation`
    and `category` fail with the error, `enable` is true, and `top` and
    `description` are null. The checks that the configuration has fail
    with that error, and the checks from the other entries and the
    other configurations are still listed and evaluate. Nix catches a
    throw or a failed assertion, and no other evaluation error. An
    entry whose `top` or `enable` fails with another error, such as an
    attribute that is missing, fails the listing for every
    configuration. The `derivation`, `category`, and `description` in
    each entry are forced when any check of the configuration is built,
    and an error there fails all of them.

    # Inputs

    Takes an attribute set with these attributes:

    `option` (AttrSet; _required_)

    : The option `caisson.checks`.

    `value` (AttrSet; _required_)

    : The option's value.

    # Type

    ```
    checkDeclarationsOf ::
      { option :: AttrSet; value :: AttrSet; }
      -> AttrSet
    ```

    Each value of the result has this shape:

    ```
    {
      derivation :: Null | Derivation;
      category :: Null | String;
      description :: Null | String;
      enable :: Bool;
      top :: Null | AttrSet;
      code :: [AttrSet];
      unreadable? :: Bool;
    }
    ```
  */
  checkDeclarationsOf =
    { option, value }:
    builtins.mapAttrs (
      name: entry:
      let
        code = definitionCodeOf option name;
        listed = builtins.seq (entry.top == null) (builtins.seq entry.enable null);
      in
      if (builtins.tryEval listed).success then
        {
          inherit (entry)
            derivation
            category
            description
            enable
            top
            ;
          inherit code;
        }
      else
        {
          derivation = listed;
          category = listed;
          description = null;
          enable = true;
          top = null;
          unreadable = true;
          inherit code;
        }
    ) value;

  # `value`, after every field of every declaration of
  # `declarations`, a set of declarations by name
  # (`checkDeclarationsOf`), is forced: its `top`, `enable`,
  # `category`, `description`, and whether its `derivation` is null.
  # The error of a declaration that is `unreadable` is raised. A
  # declaration that names in `option` the option of another module
  # that defines its `derivation`, such as `checks.<name>` under
  # `perSystem` of a flake-parts configuration, has that derivation
  # forced where the check of that declaration is built.
  declarationsConfirm =
    declarations: value:
    builtins.foldl' (
      returned: declaration:
      if declaration.unreadable or false then
        builtins.seq declaration.derivation returned
      else
        builtins.seq (declaration.top == null) (
          builtins.seq declaration.enable (
            builtins.seq (declaration.category == null) (
              builtins.seq (declaration.description == null) (
                if (declaration.option or null) == null then
                  builtins.seq (declaration.derivation == null) returned
                else
                  returned
              )
            )
          )
        )
    ) value (builtins.attrValues declarations);

  # The positions of the definitions that declare the child
  # configurations of a configuration, from its options: by
  # integration and then attribute name (`laptop` for
  # `caisson.children.nixos.laptop`), the positions
  # `definitionCodeOf` gives for that name in
  # `caisson.children.<integration>`. Reading the definitions
  # finalizes no configuration, so the childless evaluation records
  # them too, and the child configurations get them there.
  childrenCodeOf =
    options:
    genAttrs (integrationsDeclaringIn options) (
      integration:
      let
        option = options.caisson.children.${integration};
        names = unique (
          builtins.concatMap (
            definition: if builtins.isAttrs definition.value then builtins.attrNames definition.value else [ ]
          ) option.definitionsWithLocations
        );
      in
      genAttrs names (definitionCodeOf option)
    );

  # The checks a configuration records for a system, by name: the
  # default checks for that system and the checks its modules
  # declare for that system (`checkDeclarationsOf`). `what` names
  # the configuration in the messages, `type` its integration, and
  # `defaults` are the default checks by name, each
  # `{ derivation; category; description; code; }`, where `code`
  # holds the positions that declare the default check.
  #
  # A declaration with a `derivation` declares a check, and it
  # names its category. A declaration may name the option that
  # defines it in `option`, as the messages name it, such as
  # `checks.<name>` for an entry of flake-parts' `checks`. One that
  # names none is defined in `caisson.checks.<name>`. A declaration
  # without a `derivation` annotates the default check of the same name: its `category`
  # and `description` replace those of the default where they are
  # given, and its `enable` is the `enable` of the check. A
  # declaration with a `derivation` under the name of a default
  # check, a declaration without a `derivation` that has no default check to
  # annotate, and a check with no category are refused, each when
  # the `derivation`, the `category`, or the `refusal` of its entry
  # is forced. The `refusal` of an entry is null for an entry that is
  # not refused. Listing the checks forces the names and the `enable`
  # of the declarations and no other field of them, so whether a
  # declaration is refused changes no name, and listing throws no
  # refusal. A declaration that is `unreadable`
  # (`checkDeclarationsOf`) is gathered under its name, and its
  # `derivation` and its `category` fail with the error of the
  # module system.
  #
  # A declaration with a `top` declares the checks of a test top
  # configuration for `system`, the system of the evaluation result
  # (`topChecksOf`). Each recorded check carries `top`, null for a
  # check that no such declaration declares. A check of a test
  # top configuration that has the name of another check of the
  # configuration is listed once under that name, and its
  # `derivation`, its `category`, and its `refusal` fail with the
  # message that refuses the clash.
  checksOfConfiguration =
    {
      what,
      type,
      system,
      defaults,
    }:
    allDeclarations:
    let
      fromTops = filterAttrs (_: declaration: (declaration.top or null) != null) allDeclarations;
      declarations = builtins.removeAttrs allDeclarations (builtins.attrNames fromTops);
      # The enabled checks of the configuration other than
      # `evaluation`, as the refusal of an annotation of the check
      # `evaluation` names them.
      enabledOthers =
        let
          listed = declared // fromTop;
          names = builtins.filter (name: name != "evaluation" && listed.${name}.enable) (
            builtins.attrNames listed
          );
          quoted = builtins.map (name: "`${name}`") names;
          count = builtins.length quoted;
        in
        if count == 0 then
          "another of its checks is enabled"
        else if count == 1 then
          "its check ${builtins.head quoted} is enabled"
        else if count == 2 then
          "its checks ${builtins.head quoted} and ${last quoted} are enabled"
        else
          "its checks ${builtins.concatStringsSep ", " (init quoted)}, and ${last quoted} are enabled";
      entryOf =
        name:
        let
          default = defaults.${name} or null;
          declaration = declarations.${name} or null;
          option = "`caisson.checks.${name}` of ${what}, defined at ${showCode declaration.code},";
          # `{ message; }`, the message that refuses the entry, or
          # null for an entry that is not refused. Whether an entry
          # with `enable = false` is refused is evaluated where the
          # checks are listed, without its message.
          refusal =
            if default == null then
              if declaration.derivation == null && name == "evaluation" then
                {
                  message = ''
                    caisson: ${option} annotates the check `evaluation`, and the configuration
                    has no check of that name: it has the check `evaluation` only where none of
                    its other checks is enabled, and ${enabledOthers}. Remove the entry, or turn
                    off those checks.
                  '';
                }
              else if declaration.derivation == null then
                {
                  message = ''
                    caisson: ${option} annotates the check `${name}`, and the configuration
                    has no check of that name: the ${type} integration declares no default
                    check `${name}`${
                      if type == "flake-parts" then ", and no module defines `checks.${name}` for the system" else ""
                    }. Give the entry a `derivation` and a `category` to declare a check.
                  '';
                }
              else if declaration.category == null then
                {
                  message = ''
                    caisson: ${option} declares a check and names no `category`. Name a
                    category declared in `caisson.checkCategories`, such as `build` or `eval`.
                  '';
                }
              else
                null
            else if declaration != null && declaration.derivation != null then
              if (declaration.option or null) == null then
                {
                  message = ''
                    caisson: ${option} sets a `derivation`, and the ${type} integration declares a
                    default check named `${name}`, which checks this:
                      ${default.description}
                    Declare the check under another name, or leave `derivation` out to
                    annotate the default check.
                  '';
                }
              else
                {
                  message = ''
                    caisson: `${declaration.option}` of ${what}, defined at ${showCode declaration.code},
                    defines a check under the name of a default check: the ${type} integration
                    adds the check `${name}` itself, which checks this:
                      ${default.description}
                    Rename `${declaration.option}`. To give the default check a category or a
                    description, or to turn it off, define `caisson.checks.${name}` without a
                    `derivation` in place of `${declaration.option}`.
                  '';
                }
            else
              null;
          refused = value: if refusal == null then value else throw refusal.message;
          inherit (declaration) enable;
        in
        if default == null then
          builtins.removeAttrs declaration [
            "option"
            "unreadable"
          ]
          // {
            derivation = refused declaration.derivation;
            category = refused declaration.category;
            refusal = refused null;
            inherit enable;
            top = null;
          }
        else if declaration == null then
          {
            inherit (default)
              derivation
              category
              description
              code
              ;
            enable = true;
            refusal = null;
            top = null;
          }
        else
          {
            derivation = refused default.derivation;
            category = refused (
              if declaration.category != null then declaration.category else default.category
            );
            description =
              if declaration.description != null then declaration.description else default.description;
            refusal = refused null;
            inherit enable;
            code = default.code ++ declaration.code;
            top = null;
          };
      declared = genAttrs (unique (
        builtins.attrNames defaults ++ builtins.attrNames declarations
      )) entryOf;
      fromTop = builtins.foldl' (
        gathered: name:
        let
          checks = topChecksOf {
            inherit
              what
              type
              system
              defaults
              name
              ;
            declaration = fromTops.${name};
          };
          # A check of the test top configuration under the name of
          # another check of the configuration is listed once under
          # that name, and refused where it is forced. It is enabled
          # where either check is.
          clashed =
            checkName: check:
            let
              other = declared.${checkName} or gathered.${checkName} or null;
              message = ''
                caisson: `caisson.checks.${name}` of ${what}, defined at ${showCode fromTops.${name}.code},
                declares the check `${checkName}` of its test top configuration, and the
                configuration declares another check of that name. Rename the entry or the check.
              '';
            in
            if other == null then
              check
            else
              check
              // {
                derivation = throw message;
                category = throw message;
                refusal = throw message;
                enable = other.enable || check.enable;
                code = other.code ++ check.code;
              };
        in
        gathered // builtins.mapAttrs clashed checks
      ) { } (builtins.attrNames fromTops);
    in
    declared // fromTop;

  # The checks that the declaration `name` with a `top` declares for
  # `system`, by name: for each check of `top.checks.<system>`, the
  # test top configuration, an entry named `<name>-<check>`. Its category
  # and description are those of the declaration where it gives
  # them, then those of the check record of the test top configuration
  # (`caisson.manifest.checkRecord`) where it is a top configuration, and
  # the category is `build` where neither gives a category. The
  # categories the test top configuration declares are recorded among the
  # categories of the configuration (`categoriesOfTops`). `top` holds
  # `name`, the name of the declaration, `check`, the name of the
  # check in the test top configuration, and `record`, the entry of its
  # check record, null for a test top configuration that publishes none. A
  # declaration with a `top` that also sets a `derivation`, that
  # has the name of a default check of the integration, or that
  # carries a `refusal`, the message of the integration that
  # recorded it, is refused. Each check of its test top configuration is
  # still listed under its name, and is refused when its
  # `derivation`, its `category`, or its `refusal` is forced. A test
  # top configuration that has no `checks`, whose `checks` are not an
  # attribute set, or whose checks for `system` throw when they are
  # forced or are not an attribute set, gives a single entry, named
  # `<name>`, whose `derivation`, `category`, and `refusal` fail
  # with that error, so the other checks of the configuration and
  # the checks of the other configurations are listed and evaluate.
  # Nix catches a throw and no other error of evaluation, so a test
  # top configuration whose `checks` fail with another error, such as an
  # attribute that is missing, fails the listing of the checks of
  # every configuration.
  topChecksOf =
    {
      what,
      type,
      system,
      defaults,
      name,
      declaration,
    }:
    let
      option = "`caisson.checks.${name}` of ${what}, defined at ${showCode declaration.code},";
      top = declaration.top;
      published = if builtins.isAttrs (top.checks or null) then top.checks.${system} or { } else null;
      manifest = (top.caisson or { }).manifest or null;
      records = if builtins.isAttrs manifest then (manifest.checkRecord or { }).${system} or { } else { };
      # `{ message; }`, the message that refuses the declaration,
      # or null for a declaration that is not refused.
      refusal =
        if (declaration.refusal or null) != null then
          { message = declaration.refusal; }
        else if declaration.derivation != null then
          {
            message = ''
              caisson: ${option} sets both a `derivation` and a `top`. An entry with a
              `top` declares the checks of that top configuration; declare a single check in a
              separate entry.
            '';
          }
        else if defaults ? ${name} then
          {
            message = ''
              caisson: ${option} sets a `top`, and the ${type} integration declares a
              default check named `${name}`. Declare the test top configuration under another name.
            '';
          }
        else
          null;
      refused = value: if refusal == null then value else throw refusal.message;
      entryFor =
        check: derivation:
        let
          record = records.${check} or null;
          fromRecord = field: if record == null then null else record.${field} or null;
          category =
            if declaration.category != null then
              declaration.category
            else if fromRecord "category" != null then
              fromRecord "category"
            else
              "build";
        in
        {
          name = "${name}-${check}";
          value = {
            derivation = refused derivation;
            category = refused category;
            description =
              if declaration.description != null then declaration.description else fromRecord "description";
            refusal = refused null;
            inherit (declaration) enable code;
            top = {
              inherit name check record;
            };
          };
        };
      # Null where the checks of the test top configuration for `system`
      # are an attribute set, and the error of forcing them
      # otherwise.
      unlisted =
        if builtins.isAttrs published then
          null
        else if !(top ? checks) then
          throw ''
            caisson: ${option} declares the checks of a test top configuration, and
            the test top configuration has no `checks`.
          ''
        else if !(builtins.isAttrs top.checks) then
          throw ''
            caisson: ${option} declares the checks of a test top configuration, and
            `checks` of the test top configuration is not an attribute set of checks by system,
            but ${if builtins.isInt top.checks then "an" else "a"} ${builtins.typeOf top.checks}.
          ''
        else
          throw ''
            caisson: ${option} declares the checks of a test top configuration, and
            `checks.${system}` of the test top configuration is not an attribute set of checks,
            but ${if builtins.isInt published then "an" else "a"} ${builtins.typeOf published}.
          '';
    in
    if (builtins.tryEval unlisted).success then
      builtins.listToAttrs (builtins.attrValues (builtins.mapAttrs entryFor published))
    else
      {
        ${name} = {
          derivation = unlisted;
          category = unlisted;
          refusal = unlisted;
          inherit (declaration) description enable code;
          top = null;
        };
      };

  # The categories of checks that `declarations` declare, a list of
  # attribute sets of categories by name, each
  # `{ description; volatile; code; }`, merged into a single
  # attribute set. A name that several declarations declare has the same `description` and
  # `volatile` in each declaration, and it carries the positions of
  # all of them; a name declared with different properties is
  # refused when its entry is forced. A declaration with `unreadable`
  # set, whose `description` and `volatile` fail with the error of
  # the module system, gives way to any other declaration of the
  # name, so the error fails the checks of the configuration that
  # declares it and not the checks of a category another
  # configuration declares too.
  categoriesUnion = builtins.foldl' (
    merged: declared:
    merged
    // builtins.mapAttrs (
      name: category:
      let
        seen = merged.${name} or null;
        show =
          entry:
          "description ${builtins.toJSON entry.description}, volatile ${
            if entry.volatile then "true" else "false"
          }, at ${showCode entry.code}";
      in
      if seen == null || (seen.unreadable or false) then
        category
      else if category.unreadable or false then
        seen
      else if seen.description == category.description && seen.volatile == category.volatile then
        seen // { code = unique (seen.code ++ category.code); }
      else
        throw ''
          caisson: the check category `${name}` is declared with different properties:
            ${show seen}
            ${show category}
          A category has the same description and volatility wherever it is declared.
        ''
    ) declared
  ) { };

  # The direct child configurations of the configuration that
  # `manifest` describes, as `{ gathered; deferred; }`. `gathered`
  # holds those whose checks are gathered: its children, those
  # evaluated per system inside their systems included, each with its
  # attribute name and its path from `manifest`. The entry of a deferred
  # configuration is left out of `gathered`, since nothing in a
  # deferred configuration is evaluated before its args are given.
  # `deferred` holds those entries, in the same shape, so a refusal
  # can name them. A package config is left out of both, since its
  # sets are not checks.
  checkChildrenOf =
    manifest:
    let
      children = manifest.children or { };
      segment = type: name: { inherit type name; };
      direct = builtins.concatMap (
        integration:
        builtins.map (name: {
          inherit name;
          manifest = children.${integration}.${name};
          namePath = [ (segment integration name) ];
        }) (builtins.attrNames children.${integration})
      ) (builtins.filter (integration: integration != "system") (builtins.attrNames children));
      bySystem = builtins.concatMap (
        system:
        let
          node = children.system.${system};
        in
        builtins.concatMap (
          integration:
          builtins.map (name: {
            inherit name;
            manifest = node.children.${integration}.${name};
            namePath = [
              (segment "system" system)
              (segment integration name)
            ];
          }) (builtins.attrNames node.children.${integration})
        ) (builtins.attrNames (node.children or { }))
      ) (builtins.attrNames (children.system or { }));
    in
    {
      gathered = builtins.filter (child: isManifest child.manifest && child.manifest.type != "nixpkgs") (
        direct ++ bySystem
      );
      deferred = builtins.filter (child: final.caisson-core.isDeferred child.manifest) (
        direct ++ bySystem
      );
    };

  /**
    The configurations whose checks a configuration gathers, for an
    integration that walks configurations.

    The list starts with the configuration that `manifest` describes
    and goes on with the configurations nested in it, then those nested
    in them, and so on, whatever the `exported` selectors export. Each
    comes with its `namePath`, its path from the top configuration by
    attribute names, a list of `{ type, name }` segments whose `type`
    is the integration. The first configuration's `namePath` is
    [`lib.caisson.namePathOf`](lib-caisson.md#lib.caisson.namePathOf)
    `manifest`, which is empty for a top configuration, and each nested
    configuration's `namePath` extends it. A configuration evaluated
    per system has the system as a segment of type `system` above its
    name. A deferred configuration and a package config are left out,
    with the configurations nested in them.

    # Inputs

    `manifest`

    : The manifest of the configuration that gathers the checks.

    # Type

    ```
    checkNodesOf ::
      Manifest
      -> [
        {
          manifest :: Manifest;
          namePath :: [{ type :: String; name :: String; }];
        }
      ]
    ```
  */
  checkNodesOf = manifest: checkNodesUnder (final.caisson-core.namePathOf manifest) manifest;

  # The configurations whose checks the configuration of `manifest`
  # gathers (`checkNodesOf`), with `namePath` as the path of that
  # configuration.
  checkNodesUnder =
    namePath: manifest:
    [
      {
        inherit manifest namePath;
      }
    ]
    ++ builtins.concatMap (
      child: checkNodesUnder (namePath ++ child.namePath) child.manifest
    ) (checkChildrenOf manifest).gathered;

  # The paths of the deferred configurations nested directly in the
  # configurations in `nodes`, a list from `checkNodesOf`. Nothing in
  # them is evaluated, so their categories and checks do not count.
  deferredPathsOf =
    nodes:
    builtins.concatMap (
      node: builtins.map (child: node.namePath ++ child.namePath) (checkChildrenOf node.manifest).deferred
    ) nodes;

  # The checks gathered at the configuration of `manifest`, by
  # system and then published name: the checks with `enable` that
  # that configuration and the configurations nested in it
  # record (`checkNodesOf`).
  # A check is named as a configuration is in an output keyed by
  # system (`namedByPath`): its path is the `namePath` of the
  # configuration that declares it without the systems, then
  # `{ type = "check"; name; }` for the check, and the names are
  # `caisson-core.elide` over the paths of the checks gathered for
  # every system, so a check has the same name under each system it
  # is gathered for. The paths start from the top configuration, and
  # `elide` drops the segments they share, so the names of the checks
  # a configuration gathers do not depend on where it is nested.
  # A check whose name
  # is alone keeps it: the check `toplevel` of the only NixOS
  # configuration is `toplevel`. Checks of the same name gain the
  # segments that tell them apart: the check `toplevel` of the
  # NixOS configurations `nas-1` and `nas-2` are `nas-1/toplevel`
  # and `nas-2/toplevel`, and those of a NixOS configuration and a
  # system-manager configuration both named `box` are
  # `nixos/box/toplevel` and `system-manager/box/toplevel`. Beyond
  # the check name, a name keeps the segments at which paths that
  # end in the same check name fork, and a segment below a fork only
  # where the paths fork again, as `caisson-core.elide` keeps them:
  # the check `toplevel` of a NixOS configuration `b` in the
  # structural group `g`, beside a NixOS configuration `a`, is
  # `g/toplevel`. A path that ends where the paths fork keeps its
  # check name alone: the check `toplevel` of the NixOS
  # configuration `laptop` and that of the NixOS configuration
  # `installer` nested in it are `toplevel` and
  # `installer/toplevel`. Each
  # entry holds the check as the manifest records it, its name
  # there as `checkName`, its `namePath`, its `path`, `staged`,
  # whether that configuration is nested in the configuration of
  # `manifest` and declares stages, and `volatile`, from its
  # category.
  #
  # The categories are those the configurations declare, together
  # (`categoriesUnion`). An entry is refused when it is forced in
  # three cases: no configuration the top configuration gathers checks
  # from declares its category, its category is declared with
  # different properties, or `staged` holds. The names of the checks
  # are evaluated without the entries, so the derivation of a refused check
  # fails and the other checks evaluate. Checks that still share a published name for a system
  # are refused where the names are evaluated.
  gatheredChecksOf =
    manifest:
    let
      nodes = checkNodesOf manifest;
      # The path of the configuration of `manifest`, which every
      # path of `nodes` starts with.
      gatheringPath = final.caisson-core.namePathOf manifest;
      categories = categoriesUnion (builtins.map (node: node.manifest.checkCategories or { }) nodes);
      # The deferred configurations nested in the nodes, which the
      # refusal of an undeclared category names.
      deferredPaths = deferredPathsOf nodes;
      systems = unique (
        builtins.concatMap (node: builtins.attrNames (node.manifest.checks or { })) nodes
      );
      entries = builtins.concatMap (
        node:
        let
          recorded = node.manifest.checks or { };
          # Whether the configuration, nested in the configuration
          # the checks are gathered at, declares stages, which are
          # declared where the checks are gathered.
          staged =
            builtins.length node.namePath > builtins.length gatheringPath
            && (node.manifest.checkStages or { }) != { };
        in
        builtins.concatMap (
          system:
          builtins.concatMap (
            checkName:
            let
              check = recorded.${system}.${checkName};
              # The path of the check with its systems, which a
              # refusal prints. Its name is taken from the path
              # without them.
              pathWithSystems = node.namePath ++ [
                {
                  type = "check";
                  name = checkName;
                }
              ];
            in
            if check.enable then
              [
                {
                  inherit
                    system
                    check
                    checkName
                    staged
                    ;
                  inherit (node) namePath;
                  inherit pathWithSystems;
                  path = builtins.filter (segment: segment.type != "system") pathWithSystems;
                }
              ]
            else
              [ ]
          ) (builtins.attrNames recorded.${system})
        ) (builtins.attrNames recorded)
      ) nodes;
      validated =
        entry:
        let
          category = entry.check.category;
          declared = categories.${category};
        in
        if entry.staged then
          throw ''
            caisson: the check `${entry.checkName}` belongs to the configuration at
            ${showNamePath entry.namePath}, which declares stages of checks
            (`caisson.checkStages`). Stages are declared at the configuration the
            checks are gathered at, the top configuration. Declare them there.
          ''
        else if categories ? ${category} then
          # A category declared with different properties fails
          # here, so each check of the category fails with it.
          builtins.seq declared.description (
            builtins.seq declared.volatile (entry // { inherit (declared) volatile; })
          )
        else
          throw (
            ''
              caisson: the check `${entry.checkName}` of ${
                if entry.namePath == [ ] then
                  "the top configuration"
                else
                  "the configuration at ${showNamePath entry.namePath}"
              },
              declared at ${showCode entry.check.code}, names the category `${category}`, which no
              configuration the top configuration gathers checks from declares. Declare it in
              `caisson.checkCategories.${category}`, or name a declared category: ${builtins.concatStringsSep ", " (builtins.attrNames categories)}.
            ''
            + (
              if deferredPaths == [ ] then
                ""
              else
                ''
                  A category declared in a deferred configuration, or in a configuration nested in a deferred configuration, does not count. The top configuration nests the deferred ${
                    if builtins.length deferredPaths == 1 then "configuration" else "configurations"
                  } at ${builtins.concatStringsSep ", " (builtins.map showNamePath deferredPaths)}.
                ''
            )
          );
      named = namedByPath entries;
      publishFor =
        system:
        builtins.listToAttrs (
          builtins.map
            (item: {
              inherit (item) name;
              value = validated item.entry;
            })
            (
              refuseShared "checks" "checks.${system}" (builtins.filter (item: item.entry.system == system) named)
            )
        );
    in
    genAttrs systems publishFor;

  /**
    The checks gathered in a configuration, as derivations by system
    and then name.

    A top configuration publishes its checks, its check record, and its check
    category record with this function and its neighbours. The
    structural and flake-parts integrations use them for their top
    configurations.

    The checks gathered are those with `enable` that the configuration
    and the configurations nested in it record
    ([`checkNodesOf`](lib-caisson-integrations.md#lib.caisson.integrations.checkNodesOf)).
    A check is named as a configuration is named in an output keyed by
    system
    ([`namedByPath`](lib-caisson-integrations.md#lib.caisson.integrations.namedByPath)).
    Its path is the `namePath` of the configuration that declares it
    without the systems, then `{ type = "check"; name; }`. A check
    whose name no other check has keeps it, and checks of the same name gain the
    segments that tell them apart. The segments that the paths share
    are dropped, so the names of the checks that a configuration
    gathers do not depend on where it is nested.

    A check is refused, when its derivation is forced, if no
    configuration declares its category, its category is declared with
    different properties, or the configuration that declares the check
    is nested in the configuration that `manifest` describes and
    declares stages (`caisson.checkStages`). The other checks
    evaluate. Checks that still share a name for a system are refused,
    with their paths.

    # Inputs

    `manifest`

    : The manifest of the configuration that gathers the checks.

    # Type

    ```
    checksOf :: Manifest -> AttrSet
    ```
  */
  checksOf =
    manifest:
    builtins.mapAttrs (_: builtins.mapAttrs (_: entry: entry.check.derivation)) (
      gatheredChecksOf manifest
    );

  /**
    The `checks` output of a top configuration, by system and then name.

    A name in both `gathered` and `published` for the same system is
    refused, with a message that names it and says to rename the check
    or the configuration.

    # Inputs

    Takes an attribute set with these attributes:

    `gathered` (AttrSet; _required_)

    : The gathered checks that `caisson.exportedChecks` selects, by
      system and then name.

    `published` (AttrSet; _required_)

    : The checks that the configurations nested in the top configuration
      publish in `checks` through their `exportsTo`, by system and then
      name.

    # Type

    ```
    checksOutputOf ::
      { gathered :: AttrSet; published :: AttrSet; } -> AttrSet
    ```
  */
  checksOutputOf =
    { gathered, published }:
    genAttrs (unique (builtins.attrNames gathered ++ builtins.attrNames published)) (
      system:
      let
        fromGathering = gathered.${system} or { };
        fromExports = published.${system} or { };
        both = builtins.attrNames (builtins.intersectAttrs fromGathering fromExports);
      in
      if both != [ ] then
        throw ''
          caisson: checks.${system}: ${
            builtins.concatStringsSep ", " (builtins.map (name: "`${name}`") both)
          } is both a gathered check
          and a check a configuration publishes through its `exportsTo`. Rename the
          check or the configuration.
        ''
      else
        fromGathering // fromExports
    );

  # The system features a check demands of the machine that builds
  # it: the `requiredSystemFeatures` of its derivation, or, for the
  # run of a NixOS test, the features its `config.requiredFeatures`
  # turns on. The test framework builds the run with
  # `lib.lazyDerivation`, whose result carries a fixed set of
  # attributes and the `passthru` of the test, so the run has no
  # `requiredSystemFeatures` attribute. The `passthru` holds the
  # evaluated test as `config`, and its `requiredFeatures` is an
  # attribute set of booleans by feature, from which the framework
  # computes the `requiredSystemFeatures` of the derivation it builds.
  requiredFeaturesOf =
    derivation:
    if derivation ? requiredSystemFeatures then
      derivation.requiredSystemFeatures
    else if builtins.isAttrs (derivation.config or null) && derivation.config ? requiredFeatures then
      builtins.filter (feature: derivation.config.requiredFeatures.${feature}) (
        builtins.attrNames derivation.config.requiredFeatures
      )
    else
      [ ];

  # Whether a gathered check (`gatheredChecksOf`) is of a volatile
  # category. A check of a volatile category runs in a fixed-output
  # derivation (`lib.caisson.mkVolatileCheck`), and one whose
  # derivation has `drvAttrs` that declare no `outputHash` is
  # refused. The tools that act on volatility, such as `topside
  # check build`, take it from here, the check record. The `checks` output
  # uses the category of a check (`gatheredChecksOf`) and not this
  # field, so it does not refuse such a check.
  volatileOf =
    entry:
    let
      derivation = entry.check.derivation;
    in
    if !entry.volatile then
      false
    else if builtins.isAttrs (derivation.drvAttrs or null) && derivation.drvAttrs ? outputHash then
      true
    else
      throw ''
        caisson: the check `${entry.checkName}` of ${
          if entry.namePath == [ ] then
            "the top configuration"
          else
            "the configuration at ${showNamePath entry.namePath}"
        },
        declared at ${showCode entry.check.code}, is of the volatile category
        `${entry.check.category}`, and its derivation is not a fixed-output derivation:
        its `drvAttrs` declare no `outputHash`. A check of a volatile category runs in a
        fixed-output derivation, which Nix lets reach the network, and its output is a
        pass marker. Build the derivation with `lib.caisson.mkVolatileCheck`, or name a
        category that is not volatile.
      '';

  /**
    A top configuration's check record, keyed as the `checks` output is,
    by system and then published name.

    For each check, the record has these fields:

    - `name` and `system` are the published name and the system.
    - `from.namePath` is the path from the top configuration to the
      configuration that declares the check, by the names declared.
      `from.check` is the name of the check in that configuration.
    - `category` and `description` are those that the check records.
      `volatile` comes from the category.
    - `requiredFeatures` is the system features that a machine needs
      to build the check. These are its derivation's
      `requiredSystemFeatures`, or the features that a NixOS test's
      `config.requiredFeatures` turns on.
    - `code` is the positions of the definitions that declare the
      check.
    - `top` is for a check of a test top configuration that a
      `caisson.checks` entry declares with a `top`. It has `name`, that
      entry's name; `check`, the check's name in the test top configuration;
      and `record`, the check's entry in the test top configuration's check
      record. `record` is null when
      the test top configuration publishes no check record. `top` is null for
      every other check.

    `volatile` is refused for a check of a volatile category whose
    derivation is not a fixed-output derivation: its `drvAttrs`
    declare no `outputHash`. Build such a check with
    [`mkVolatileCheck`](lib-caisson.md#lib.caisson.mkVolatileCheck).
    The `checks` output uses the category and not this field, so it
    does not refuse such a check. The flake-parts and structural
    top configurations publish the record in their manifest as
    `checkRecord`.

    # Inputs

    `manifest`

    : The manifest of the top configuration.

    # Type

    ```
    checkRecordOf :: Manifest -> AttrSet
    ```

    Each entry of the record has this shape:

    ```
    {
      name :: String;
      system :: String;
      from :: {
        namePath :: [{ type :: String; name :: String; }];
        check :: String;
      };
      category :: String;
      description :: Null | String;
      volatile :: Bool;
      requiredFeatures :: [String];
      code :: [AttrSet];
      top :: Null | {
        name :: String;
        check :: String;
        record :: Null | AttrSet;
      };
    }
    ```
  */
  checkRecordOf =
    manifest:
    builtins.mapAttrs (
      system:
      builtins.mapAttrs (
        name: entry: {
          inherit name system;
          from = {
            inherit (entry) namePath;
            check = entry.checkName;
          };
          inherit (entry.check)
            category
            description
            code
            top
            ;
          volatile = volatileOf entry;
          requiredFeatures = requiredFeaturesOf entry.check.derivation;
        }
      )
    ) (gatheredChecksOf manifest);

  /**
    A top configuration's check category record, keyed by category name.

    It contains the categories that the top configuration and the configurations
    nested in it record
    ([`checkNodesOf`](lib-caisson-integrations.md#lib.caisson.integrations.checkNodesOf)).
    It also contains the categories that the test top configurations in their
    `caisson.checks` declare. These are the categories declared for
    the checks that the top configuration gathers. Each entry is
    `{ description; volatile; }`, the shape that a manifest's
    `checkCategories` uses. A category declared with different
    properties is refused when its entry is forced, and the other entries
    can be forced. The flake-parts and structural top configurations publish
    the record in their manifest as `checkCategoryRecord`.

    # Inputs

    `manifest`

    : The manifest of the top configuration.

    # Type

    ```
    checkCategoryRecordOf :: Manifest -> AttrSet
    ```

    Each entry of the record has the shape
    `{ description :: String; volatile :: Bool; }`.
  */
  checkCategoryRecordOf =
    manifest:
    let
      declared = builtins.map (node: node.manifest.checkCategories or { }) (checkNodesOf manifest);
    in
    builtins.mapAttrs (_: category: {
      inherit (category) description volatile;
    }) (categoriesUnion declared);
}
