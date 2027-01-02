# SPDX-License-Identifier: MIT
#
# The activation of home configurations and their profiles: the
# configuration above that activates a configuration, the markers and
# drift checks of activation, and the profile of a configuration that
# is activated apart from a system configuration.
{
  final,
  closure-lib,
  h,
}:
let
  inherit (h)
    activatedApartOf
    activatedByOf
    activatingAncestorOf
    checkedAncestorsOf
    digestOf
    driftCheckOf
    exportsOf
    markerFileName
    placeOf
    profileFontDirsOf
    safeName
    standaloneActivationOf
    ;
  inherit (final.caisson-core.lists)
    unique
    init
    last
    ;
in
{
  /**
    Whether an entry that a configuration exports belongs to it, for a
    reader of one integration's configurations.

    `belongsHere type entry` takes `entry`, an entry of a
    configuration's `caisson.exports.configurations`. It is true when
    no configuration of the integration `type` sits between the entry
    and that configuration. The entry's path runs from that
    configuration's children down to the entry. So the entry belongs
    to the configuration when no segment of the path before the last
    is of `type`. Segments of other integrations and systems do not
    count.

    The caisson-colmena integration builds its nodes from the NixOS
    configurations that belong to it in this sense.
    `belongsHere "nixos"` keeps a NixOS configuration nested in a disk
    layout or a structural group, and leaves out a NixOS configuration
    that a node declares, such as an image. The nix-topology
    integration selects entries the same way.

    # Inputs

    `type`

    : The integration whose configurations the function returns.

    `entry`

    : An entry of `caisson.exports.configurations`.

    # Type

    ```
    belongsHere :: String -> AttrSet -> Bool
    ```
  */
  belongsHere = type: entry: !(builtins.any (segment: segment.type == type) (init entry.path));

  /**
    The nearest configuration above a manifest whose integration is
    one of a list, or null when there is none.

    The manifest records the nearest ancestor of each integration. Of
    those, the nearest is the ancestor with the most ancestors itself.
    The home-manager and hjem integrations find the NixOS, nix-darwin,
    or system-manager configuration above a configuration with
    `nearestOf [ "nixos" "nix-darwin" "system-manager" ]`.

    # Inputs

    `types`

    : The integration names.

    `manifest`

    : The manifest of the configuration to look above.

    # Type

    ```
    nearestOf :: [String] -> Manifest -> Null | Manifest
    ```
  */
  nearestOf =
    types: manifest:
    builtins.foldl' (
      found: type:
      let
        candidate = (manifest.nearest or { }).${type} or null;
      in
      if candidate == null then
        found
      else if found == null || builtins.length candidate.ancestors > builtins.length found.ancestors then
        candidate
      else
        found
    ) null types;

  /**
    The nearest configuration above a manifest that has an activation.

    This function and its neighbours say which configuration activates
    a nested configuration, and which configurations its standalone
    activation checks for drift, as
    [Drift detection](lib.md#drift-detection-caissonactivation-marker-moduleshomemanagercaissonactivation-drift)
    describes. Caisson's activation and profile modules use
    them, and so does an integration whose configurations are
    activated.

    The activation is the `activation` that
    [`mkModuleConfiguration`](lib-caisson-integrations.md#lib.caisson.integrations.mkModuleConfiguration)
    records. The result is that configuration's childless manifest, or
    null when there is none. A home-manager configuration nested in a
    NixOS configuration finds the NixOS configuration. An nvf
    configuration nested in that home-manager configuration finds the
    home-manager configuration.

    # Inputs

    `manifest`

    : The manifest of the configuration to look above.

    # Type

    ```
    activatingAncestorOf :: Manifest -> Null | Manifest
    ```
  */
  activatingAncestorOf =
    manifest:
    let
      found = builtins.filter (ancestor: (ancestor.activation or null) != null) (
        manifest.ancestors or [ ]
      );
    in
    if found == [ ] then null else last found;

  /**
    The activation of a NixOS, nix-darwin, or system-manager
    configuration.

    An integration whose configurations are activated describes the
    activation with this value and its neighbours, and the marker
    modules write the marker with them. The `activation` that an
    integration passes to
    [`mkModuleConfiguration`](lib-caisson-integrations.md#lib.caisson.integrations.mkModuleConfiguration)
    has `identity` and `marker`, each a function of a manifest. It
    also has `standsAlone`, true for a configuration that is applied
    on the computer it describes.

    `systemConfigurationActivation` is that value for a NixOS,
    nix-darwin, or system-manager configuration. Its identity is the
    store path of the configuration's system, `outputs.toplevel`, and
    null for a configuration that builds none. Its marker is
    `/etc/caisson/marker.json`, which the generic module
    `caisson/activation-marker` writes. The `default` modules of the
    `nixos`, `darwin`, and `systemManager` classes import it. It
    stands alone. A NixOS configuration nested
    in another NixOS configuration, such as an image, is applied on a
    different computer, and the marker under `/etc` that it finds
    there is the marker it wrote. So it checks nothing above it. The
    nixos, nix-darwin, system-manager, and microvm integrations pass
    it. The nixos-minimal integration passes no activation, as it
    builds no system. A nixos-minimal configuration therefore activates
    no home-manager or hjem configuration nested in it.

    # Type

    ```
    systemConfigurationActivation ::
      {
        standsAlone :: Bool;
        identity :: Manifest -> Null | String;
        marker :: Manifest -> String;
      }
    ```
  */
  systemConfigurationActivation = {
    standsAlone = true;
    identity =
      manifest: if (manifest.outputs or { }) ? toplevel then manifest.outputs.toplevel.outPath else null;
    marker = _manifest: "/etc/caisson/marker.json";
  };

  /**
    The file name of the marker of a configuration that is activated
    for a user.

    The name is `<integration>-<name>.json`. `<name>` is the
    configuration's attribute name, such as `alice` for
    `caisson.children.home-manager.alice`. For a top configuration it
    is the `name` given to `mkLib`, or `default` when that call has no
    `name`. Each `/`, `"`, `$`, backtick, and `\` in it is replaced by
    `_`, since the shell reads those inside double quotes. The
    home-manager and hjem integrations name their markers with it, and
    a NixOS configuration's marker records the profiles of a nested
    configuration under it.

    # Inputs

    `manifest`

    : The configuration's manifest.

    # Type

    ```
    markerFileName :: Manifest -> String
    ```

    # Examples

    ```nix
    markerFileName {
      type = "home-manager";
      name = "alice";
    }
    => "home-manager-alice.json"
    ```
  */
  markerFileName =
    manifest:
    "${manifest.type}-${
      builtins.replaceStrings [ "/" "\"" "$" "`" "\\" ] [ "_" "_" "_" "_" "_" ] (
        manifest.name or "default"
      )
    }.json";

  # The digest a marker holds for an identity: the SHA-256 of its
  # store path. Computing the store path runs the childless
  # evaluation and builds nothing, and the digest refers to no store
  # path, so a marker that holds it depends on nothing. The digest
  # is compared and not read as a path.
  digestOf = identity: builtins.hashString "sha256" identity;

  /**
    What a configuration's activation writes into its marker, computed
    from its childless manifest.

    `path` is the shell text of the marker's path. `identity` is the
    SHA-256 digest of the identity's store path. Computing the
    store path runs the childless evaluation and builds nothing, and
    the digest refers to no store path, so a marker that contains it
    depends on nothing. `text` is the JSON
    `{ "identity": "<digest>" }`. The result is null when the
    configuration has no activation or no identity.

    # Inputs

    `manifest`

    : The configuration's manifest.

    # Type

    ```
    markerOf ::
      Manifest
      -> Null | { path :: String; identity :: String; text :: String; }
    ```
  */
  markerOf =
    manifest:
    let
      activation = manifest.activation or null;
      childless = manifest.childlessManifest or manifest;
      identity = if activation == null then null else activation.identity childless;
    in
    if identity == null then
      null
    else
      {
        path = activation.marker childless;
        identity = digestOf identity;
        text = builtins.toJSON { identity = digestOf identity; };
      };

  /**
    The profiles of a configuration that switching the NixOS or
    nix-darwin configuration above sets, by profile name.

    Those are the profiles with `setBy = "systemConfiguration"` in the
    configuration's profile adapter, `activation.profileAdapter`. Each
    value is the SHA-256 digest of the store path that the profile
    points at once the configuration is applied. The result is empty for a
    configuration without a profile adapter, or whose profiles the
    configuration above does not set. The configuration above records
    these digests in its marker, and the configuration's drift check
    compares them
    ([`driftCheckOf`](lib-caisson-integrations.md#lib.caisson.integrations.driftCheckOf)).

    # Inputs

    `manifest`

    : The configuration's manifest.

    # Type

    ```
    profilesSetBySystemConfiguration :: Manifest -> AttrSet
    ```
  */
  profilesSetBySystemConfiguration =
    manifest:
    let
      adapter = (manifest.activation or { }).profileAdapter or null;
      profiles = if adapter == null then { } else (adapter manifest).profiles;
    in
    builtins.mapAttrs (_: profile: digestOf (toString profile.holds)) (
      final.filterAttrs (_: profile: profile.setBy == "systemConfiguration") profiles
    );

  /**
    Whether a configuration activates an entry that it exports.

    `activatedByOf manifest entry` takes `entry`, an entry of
    `caisson.exports.configurations` in the configuration that
    `manifest` describes. It is true when that configuration activates
    the entry: the entry has an activation that does not stand alone,
    and the configuration is the nearest configuration above the entry
    with an activation
    ([`activatingAncestorOf`](lib-caisson-integrations.md#lib.caisson.integrations.activatingAncestorOf)).

    # Inputs

    `manifest`

    : The manifest of the configuration that exports the entry.

    `entry`

    : An entry of its `caisson.exports.configurations`.

    # Type

    ```
    activatedByOf :: Manifest -> AttrSet -> Bool
    ```
  */
  activatedByOf =
    manifest: entry:
    let
      ancestor = activatingAncestorOf entry.manifest;
    in
    (entry.manifest.activation or null) != null
    && !(entry.manifest.activation.standsAlone or false)
    && ancestor != null
    && placeOf ancestor == placeOf manifest;

  /**
    The configurations above a configuration that its standalone
    activation checks for drift, nearest first.

    They are the configurations with an activation above it, up to and
    including the first that stands alone, such as a NixOS
    configuration. An activation that starts from a configuration also
    activates the configurations nested in it, and those check
    nothing. The configurations above it are not activated, and each
    of them can be built from another version of the source than this
    configuration. Any configuration above can add to a configuration
    through its `caisson.forChildren`, so a configuration two levels up
    can change it without changing its parent. The check
    therefore covers each configuration with an activation above it,
    and not only the nearest. What is above the first that stands
    alone is applied on another computer.

    The list is empty for a configuration that has no activation, that
    stands alone, or that cannot be activated apart
    ([`activatedApartOf`](lib-caisson-integrations.md#lib.caisson.integrations.activatedApartOf)).
    Only an activation that starts above such a configuration
    activates it, and there is nothing to check.

    # Inputs

    `manifest`

    : The configuration's manifest.

    # Type

    ```
    checkedAncestorsOf :: Manifest -> [Manifest]
    ```
  */
  checkedAncestorsOf =
    manifest:
    let
      activating = builtins.filter (ancestor: (ancestor.activation or null) != null) (
        final.lists.reverseList (manifest.ancestors or [ ])
      );
      upToStandingAlone =
        ancestors:
        if ancestors == [ ] then
          [ ]
        else
          let
            nearest = builtins.head ancestors;
          in
          [ nearest ]
          ++ (
            if nearest.activation.standsAlone or false then [ ] else upToStandingAlone (builtins.tail ancestors)
          );
    in
    if
      (manifest.activation or null) == null
      || (manifest.activation.standsAlone or false)
      || !(activatedApartOf manifest)
    then
      [ ]
    else
      upToStandingAlone activating;

  /**
    Whether a configuration can be activated apart from the
    configurations above it.

    It is true when the top configuration publishes the configuration, and
    with it the standalone activation that every integration with an
    activation publishes beside the configuration, such as
    `homeConfigurations.<name>.activationPackage`. The configuration is
    published under a name
    ([`exportsOf`](lib-caisson-integrations.md#lib.caisson.integrations.exportsOf)).
    The top configuration, the first configuration above it other than the
    library and the systems, is not published under a name, as a
    structural or flake-parts configuration is not. A top configuration that
    is published under a name, such as a NixOS or a hjem
    configuration, publishes none of the configurations nested in it.
    The `caisson.exported.<integration>` selectors of the
    configurations in between are not applied, so a configuration that a
    selector leaves out counts as published.

    # Inputs

    `manifest`

    : The configuration's manifest.

    # Type

    ```
    activatedApartOf :: Manifest -> Bool
    ```
  */
  activatedApartOf =
    manifest:
    let
      # The configurations above, from the top configuration down: the
      # ancestors without the manifest of the library and the nodes
      # of the systems.
      configurations = builtins.filter (
        ancestor:
        !(builtins.elem (ancestor.type or "lib") [
          "lib"
          "system"
        ])
      ) (manifest.ancestors or [ ]);
    in
    configurations != [ ]
    && exportsOf manifest != [ ]
    && exportsOf (builtins.head configurations) == [ ];

  /**
    Whether an exported entry's standalone activation checks the
    marker of the configuration that exports it.

    `checksMarkerOf manifest entry` is true when the configuration that
    `manifest` describes is in
    [`checkedAncestorsOf`](lib-caisson-integrations.md#lib.caisson.integrations.checkedAncestorsOf)
    of the entry's manifest. The `activation-marker` modules write the
    marker only then.

    # Inputs

    `manifest`

    : The manifest of the configuration that exports the entry.

    `entry`

    : An entry of its `caisson.exports.configurations`.

    # Type

    ```
    checksMarkerOf :: Manifest -> AttrSet -> Bool
    ```
  */
  checksMarkerOf =
    manifest: entry:
    builtins.any (ancestor: placeOf ancestor == placeOf manifest) (checkedAncestorsOf entry.manifest);

  # Where a configuration is in the tree of configurations: the integration and the name
  # of each configuration from the top configuration down to it, the nodes of the
  # systems included. Configurations at the same depth have
  # different places, such as a home-manager configuration and a
  # hjem configuration nested in the same NixOS configuration, and the
  # manifests of the childless and the full evaluation of a
  # configuration have the same place.
  placeOf =
    manifest:
    builtins.map (node: "${node.type or "lib"}/${toString (node.name or "")}") (
      (manifest.ancestors or [ ]) ++ [ manifest ]
    );

  /**
    The shell text with which a configuration's standalone activation
    checks for drift.

    An integration whose configurations are activated builds its
    standalone activation with this function and
    [`standaloneActivationOf`](lib-caisson-integrations.md#lib.caisson.integrations.standaloneActivationOf).

    For each configuration in
    [`checkedAncestorsOf`](lib-caisson-integrations.md#lib.caisson.integrations.checkedAncestorsOf)
    `manifest` that has an identity, the check compares that
    configuration's marker with the digest of its identity as this
    configuration was built for it. It prints a warning to standard
    error when the marker is missing or records another identity, and
    does not stop the activation. The text is empty when no
    configuration above has an identity to check. The activation that
    a configuration above runs as part of its activation includes no
    check: it activates this configuration in the version it was built
    with.

    The identity of the configuration above leaves out its child
    configurations, so the identity is the same when this
    configuration changes. For each profile in `profiles`, the check
    therefore also compares the digest that the marker above records
    with the digest of what the profile points at in this configuration.
    It prints a warning when they differ: then this configuration was
    built from another version than the switch applied, and the
    profile points at what the switch applied.

    # Inputs

    The first argument is an attribute set with these attributes:

    `jq` (String; _required_)

    : The path of a jq executable.

    `optionText` (String; _required_)

    : The option that turns the warning off, for the message.

    `profiles` (AttrSet; default `{ }`)

    : The profiles of this configuration that the configuration above,
      which stands alone, sets
      ([`profilesSetBySystemConfiguration`](lib-caisson-integrations.md#lib.caisson.integrations.profilesSetBySystemConfiguration)).

    `manifest`

    : The configuration's manifest.

    # Type

    ```
    driftCheckOf ::
      {
        jq :: String;
        optionText :: String;
        profiles? :: AttrSet;
      }
      -> Manifest
      -> String
    ```
  */
  driftCheckOf =
    {
      jq,
      optionText,
      profiles ? { },
    }:
    manifest:
    let
      self = "the ${manifest.type} configuration `${manifest.name or "(unnamed)"}`";
      # A line of the warning, quoted for the shell as it is. The
      # names in it are in backticks, which the shell would run
      # inside double quotes.
      say = text: "echo ${final.escapeShellArg text} >&2";
      # The name under which the marker of the configuration above records the
      # profiles of this configuration.
      key = markerFileName manifest;
      # The check against the marker of `ancestor`.
      checkAgainst =
        ancestor:
        let
          expected = ancestor.activation.identity ancestor;
          marker = ancestor.activation.marker ancestor;
          above = "the ${ancestor.type} configuration `${ancestor.name or "(unnamed)"}`";
          # The digest of the identity, quoted for the shell. A
          # digest is hexadecimal, so quoting it whole is enough.
          escaped = "'${digestOf expected}'";
          profileCheck = name: digest: ''
            _caissonProfile="$(${jq} -r --arg key ${final.escapeShellArg key} --arg name ${final.escapeShellArg name} '.profiles[$key][$name] // empty' < "$_caissonMarker")"
            if [ "$_caissonProfile" != '${digest}' ]; then
              ${say "WARNING: the `${name}` profile of ${self}, which ${above} sets, holds another version than this configuration was built with."}
              ${say "  digest of what ${above} put in the profile:"}
              echo "    ''${_caissonProfile:-unknown}" >&2
              ${say "  digest of what this configuration puts in the profile:"}
              echo "    ${digest}" >&2
              ${say "  Activate ${above} with this version of ${self},"}
              ${say "  or set ${optionText} to false in ${self}."}
            fi
          '';
          # The checks of the profiles, each on separate lines after
          # the check of the identity, against the configuration
          # that stands alone, whose marker records them.
          profileChecks =
            if ancestor.activation.standsAlone or false then
              final.concatStrings (final.mapAttrsToList (name: digest: "\n" + profileCheck name digest) profiles)
            else
              "";
        in
        if expected == null then
          ""
        else
          ''
            _caissonMarker="${marker}"
            if [ ! -f "$_caissonMarker" ]; then
              echo "WARNING: $_caissonMarker does not exist." >&2
              ${say "  ${self} is nested in ${above},"}
              ${say "  and the activation of ${above} has not recorded what it applied."}
              ${say "  Activate ${above} as this configuration was built with it,"}
              ${say "  or set ${optionText} to false in ${self}."}
            else
              _caissonApplied="$(${jq} -r '.identity // empty' < "$_caissonMarker")"
              if [ "$_caissonApplied" != ${escaped} ]; then
                ${say "WARNING: ${self} was built for a version of ${above} that differs from the version that is applied."}
                ${say "  digest of the version applied (its child configurations left out):"}
                echo "    ''${_caissonApplied:-unknown}" >&2
                ${say "  digest of the version built for (its child configurations left out):"}
                echo "    "${escaped} >&2
                ${say "  Activate ${above} as this configuration was built with it,"}
                ${say "  or set ${optionText} to false in ${self}."}
              fi${profileChecks}
            fi
          '';
    in
    final.concatStrings (builtins.map checkAgainst (checkedAncestorsOf manifest));

  /**
    Builds a configuration's standalone activation from its activation
    without a check.

    The result's `activate` is a program that runs `check`, then
    `arguments`, then `activate` from `package` with the same
    arguments. The other entries are links to those of `package`,
    except the entries that `omit` lists, so a tool that uses more
    than `activate` finds them. The program is also the `passthru`
    attribute `activate`, whose `text` is the program. When `check` is
    empty, the result is `package`, so a configuration with nothing
    above it to check has one activation. The home-manager integration
    omits `gen-version`, so that `home-manager switch` does not set the
    profile itself.

    # Inputs

    Takes an attribute set with these attributes:

    `pkgs` (AttrSet; _required_)

    : The package set that builds the activation.

    `package` (Derivation; _required_)

    : The activation without a check.

    `check` (String; _required_)

    : The drift check, as
      [`driftCheckOf`](lib-caisson-integrations.md#lib.caisson.integrations.driftCheckOf)
      gives it.

    `omit` ([String]; default `[ ]`)

    : The entries of `package` that the standalone activation leaves
      out.

    `arguments` (String; default `""`)

    : Shell text that the program runs after `check` and before
      `package`'s `activate`. It can change the arguments with
      `set --`.

    # Type

    ```
    standaloneActivationOf ::
      {
        pkgs :: AttrSet;
        package :: Derivation;
        check :: String;
        omit? :: [String];
        arguments? :: String;
      }
      -> Derivation
    ```
  */
  standaloneActivationOf =
    {
      pkgs,
      package,
      check,
      omit ? [ ],
      arguments ? "",
    }:
    if check == "" then
      package
    else
      let
        activate = pkgs.writeTextFile {
          name = "activate";
          executable = true;
          text = ''
            #!${pkgs.runtimeShell}
            set -eu
            ${check}
            ${arguments}
            exec ${package}/activate "$@"
          '';
        };
      in
      pkgs.runCommand "${package.name}-standalone"
        {
          passthru = { inherit activate; };
        }
        ''
          mkdir $out
          # `dotglob` links the entries whose names start with `.`, and
          # `nullglob` makes an empty `package` link nothing.
          shopt -s dotglob nullglob
          for entry in ${package}/*; do
            ln -s "$entry" "$out/$(basename "$entry")"
          done
          rm -f $out/activate ${
            final.concatMapStringsSep " " (entry: "\"$out\"/${final.escapeShellArg entry}") omit
          }
          ln -s ${activate} $out/activate
        '';

  /**
    A configuration's attribute name for use in a path.

    The result is `default` for null. Each `/`, `"`, `$`, backtick,
    and `\` is replaced by `_`, since the shell reads those inside
    double quotes.

    # Inputs

    `name`

    : The attribute name, or null.

    # Type

    ```
    safeName :: Null | String -> String
    ```

    # Examples

    ```nix
    safeName "work/laptop"
    => "work_laptop"
    safeName null
    => "default"
    ```
  */
  safeName =
    name:
    builtins.replaceStrings [ "/" "\"" "$" "`" "\\" ] [ "_" "_" "_" "_" "_" ] (
      if name == null then "default" else name
    );

  /**
    The outputs of a configuration that is a program a person runs,
    such as a Neovim, kept in a Nix profile, the way a home-manager
    configuration keeps its generations in the home-manager profile.

    The nvf, nixvim, and nemacs integrations keep their programs in
    Nix profiles with this function and its neighbours, as
    [Profiles](lib.md#profiles-caissonprofile-activation) describes.
    Caisson's profile activation modules activate the profiles with
    them.

    The profile's path depends on the nearest configuration above with
    an activation
    ([`activatingAncestorOf`](lib-caisson-integrations.md#lib.caisson.integrations.activatingAncestorOf)).
    When that configuration stands alone, as a NixOS, nix-darwin, or
    system-manager configuration does, the profile is a system
    profile, `/nix/var/nix/profiles/caisson/<kind>/<name>`, with
    `scope = "system"`. That configuration activates it as root.
    Otherwise, and for a top configuration, it is a user profile,
    `$HOME/.local/state/caisson/profiles/<kind>/<name>`, with
    `scope = "user"`. The path uses `$HOME` and not
    `$XDG_STATE_HOME`, since the units of a NixOS configuration run
    without `$XDG_STATE_HOME`, and a shell may set it. `<name>` is
    [`safeName`](lib-caisson-integrations.md#lib.caisson.integrations.safeName)
    of the configuration's attribute name, and of the `name` given to
    `mkLib` for a top configuration. The configuration above
    activates the profile each time it is activated, so activating it
    puts the profile back to what it declares.

    The result has these attributes:

    - `activationPackage` contains `activate`, which points the profile at
      `package` with `nix build --profile` when the profile points
      elsewhere. That also makes the profile a garbage-collector root.
      Activating the same generation again adds no generation. After
      such a switch, `activate` refreshes the fontconfig cache of the
      profile's `share/fonts` directory, when there is one.
    - `standaloneActivationPackage` is
      [`standaloneActivationOf`](lib-caisson-integrations.md#lib.caisson.integrations.standaloneActivationOf)
      over `activationPackage`, with the check that
      [`driftCheckOf`](lib-caisson-integrations.md#lib.caisson.integrations.driftCheckOf)
      gives with ``optionText = "`caisson.drift.warn`"``. With
      `warn = false`, it has no check. The configuration above runs
      `activationPackage`, which checks nothing.
    - `profile` is what the configuration above takes from the
      manifest: `path`, the shell text of the profile path, `kind`,
      `name`, `scope`, and `package`, what the profile points at. The
      configuration above adds the profile's `bin` directory to its
      shells' `PATH`.

    # Inputs

    Takes an attribute set with these attributes:

    `pkgs` (AttrSet; _required_)

    : The package set that builds the activation.

    `manifest` (Manifest; _required_)

    : The configuration's manifest.

    `kind` (String; _required_)

    : The kind of program, the directory of its profiles, such as
      `"nvf"`.

    `package` (Derivation; _required_)

    : What the profile points at.

    `warn` (Bool; default `true`)

    : Whether the standalone activation checks for drift.

    # Type

    ```
    profileOf ::
      {
        pkgs :: AttrSet;
        manifest :: Manifest;
        kind :: String;
        package :: Derivation;
        warn? :: Bool;
      }
      -> {
        activationPackage :: Derivation;
        standaloneActivationPackage :: Derivation;
        profile :: {
          path :: String;
          kind :: String;
          name :: String;
          package :: Derivation;
          scope :: String;
        };
      }
    ```
  */
  profileOf =
    {
      pkgs,
      manifest,
      kind,
      package,
      warn ? true,
    }:
    let
      ancestor = activatingAncestorOf manifest;
      ofSystem = ancestor != null && (ancestor.activation.standsAlone or false);
      name = safeName (manifest.name or null);
      path =
        if ofSystem then
          "/nix/var/nix/profiles/caisson/${kind}/${name}"
        else
          "$HOME/.local/state/caisson/profiles/${kind}/${name}";
      check =
        if warn then
          driftCheckOf {
            jq = "${pkgs.jq}/bin/jq";
            optionText = "`caisson.drift.warn`";
          } manifest
        else
          "";
      activationPackage = pkgs.writeTextFile {
        name = "${kind}-${name}-activation";
        destination = "/activate";
        executable = true;
        text = ''
          #!${pkgs.runtimeShell}
          set -eu
          profile="${path}"
          ${pkgs.coreutils}/bin/mkdir -p "$(${pkgs.coreutils}/bin/dirname "$profile")"
          if [ "$(${pkgs.coreutils}/bin/readlink -f "$profile" 2>/dev/null || true)" != '${package}' ]; then
            ${pkgs.nix}/bin/nix --extra-experimental-features nix-command build --no-link --profile "$profile" '${package}'
            if [ -d "$profile/share/fonts" ]; then
              ${pkgs.fontconfig}/bin/fc-cache -f "$profile/share/fonts" || true
            fi
          fi
        '';
      };
    in
    {
      inherit activationPackage;
      standaloneActivationPackage = standaloneActivationOf {
        inherit pkgs check;
        package = activationPackage;
      };
      profile = {
        inherit
          path
          kind
          name
          package
          ;
        scope = if ofSystem then "system" else "user";
      };
    };

  /**
    The exported entries that a configuration activates as profiles
    ([`profileOf`](lib-caisson-integrations.md#lib.caisson.integrations.profileOf)).

    `profilesActivatedBy manifest configurations` gives the entries of
    `configurations`, the configuration's
    `caisson.exports.configurations`, with a `profile` output,
    evaluated for the configuration's system, that the configuration
    activates
    ([`activatedByOf`](lib-caisson-integrations.md#lib.caisson.integrations.activatedByOf)).
    A home-manager configuration nested in this configuration
    activates the profiles nested in it, so those are left out.

    # Inputs

    `manifest`

    : The configuration's manifest.

    `configurations`

    : Its `caisson.exports.configurations`.

    # Type

    ```
    profilesActivatedBy :: Manifest -> [AttrSet] -> [AttrSet]
    ```
  */
  profilesActivatedBy =
    manifest: configurations:
    builtins.filter (
      entry:
      (entry.manifest.outputs or { }) ? profile
      && (entry.manifest.system or null) == (manifest.system or null)
      && activatedByOf manifest entry
    ) configurations;

  /**
    The assertion with which a configuration refuses the profiles it
    activates when more than one of them has the same profile path.

    `profileClashAssertionOf manifest what profiles` checks
    `profiles`, the entries the configuration activates
    ([`profilesActivatedBy`](lib-caisson-integrations.md#lib.caisson.integrations.profilesActivatedBy)).
    A profile's path is made of its kind and its name, so two
    configurations of the same kind and name, nested in different
    places under the configuration, would share the profile and its
    unit. `what` names the configuration in the message. The message
    lists each such path with the places of the configurations that
    share it, from below the configuration and without the system
    nodes, and says to give each a different name.

    # Inputs

    `manifest`

    : The configuration's manifest.

    `what`

    : The configuration's name in the message.

    `profiles`

    : The entries that the configuration activates as profiles.

    # Type

    ```
    profileClashAssertionOf ::
      Manifest
      -> String
      -> [AttrSet]
      -> { assertion :: Bool; message :: String; }
    ```
  */
  profileClashAssertionOf =
    manifest: what: profiles:
    let
      depth = builtins.length (manifest.ancestors or [ ]) + 1;
      pathOf = entry: entry.manifest.outputs.profile.path;
      showPlace =
        entry:
        builtins.concatStringsSep " / " (
          builtins.map (node: "${node.type} ${toString node.name}") (
            builtins.filter (node: (node.type or null) != "system") (
              final.lists.drop depth ((entry.manifest.ancestors or [ ]) ++ [ entry.manifest ])
            )
          )
        );
      placesAt =
        path: unique (builtins.map showPlace (builtins.filter (entry: pathOf entry == path) profiles));
      clashing = builtins.filter (path: builtins.length (placesAt path) > 1) (
        unique (builtins.map pathOf profiles)
      );
    in
    {
      assertion = clashing == [ ];
      message = ''
        caisson: ${what} activates more than one configuration with the same profile path.
        ${builtins.concatStringsSep "\n" (
          builtins.map (path: "  ${path}: ${builtins.concatStringsSep ", " (placesAt path)}") clashing
        )}
        Give each of these configurations a different name.
      '';
    };

  /**
    The fontconfig `<dir>` elements for the fonts of some profiles.

    `profileFontDirsOf paths` gives an element for the `share/fonts`
    directory of each profile in `paths`. It writes `~` for `$HOME`,
    which fontconfig expands. A profile with no such directory adds no
    font, and fontconfig ignores the element.

    # Inputs

    `paths`

    : The profile paths, as shell text that may name `$HOME`.

    # Type

    ```
    profileFontDirsOf :: [String] -> String
    ```

    # Examples

    ```nix
    profileFontDirsOf [ "$HOME/.local/state/caisson/profiles/nvf/default" ]
    => "<dir>~/.local/state/caisson/profiles/nvf/default/share/fonts</dir>\n"
    ```
  */
  profileFontDirsOf =
    paths:
    builtins.concatStringsSep "" (
      builtins.map (
        path: "<dir>${builtins.replaceStrings [ "$HOME" ] [ "~" ] path}/share/fonts</dir>\n"
      ) paths
    );

  /**
    The elements that
    [`profileFontDirsOf`](lib-caisson-integrations.md#lib.caisson.integrations.profileFontDirsOf)
    gives, as a whole fontconfig file, for a configuration that has no
    option to add them to.

    # Inputs

    `paths`

    : The profile paths, as shell text that may name `$HOME`.

    # Type

    ```
    profileFontsConfOf :: [String] -> String
    ```
  */
  profileFontsConfOf = paths: ''
    <?xml version="1.0"?>
    <!DOCTYPE fontconfig SYSTEM "urn:fontconfig:fonts.dtd">
    <fontconfig>
    ${profileFontDirsOf paths}</fontconfig>
  '';
}
