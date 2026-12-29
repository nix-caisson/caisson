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
  # True when `entry`, an entry of `caisson.exports.configurations`
  # of a configuration, belongs to that configuration as a reader of
  # the configurations of the integration `type`: no configuration
  # of `type` sits between the two, so the nearest configuration
  # above the entry that a reader of `type` stops at is that
  # configuration. The path of the entry runs from the children of that
  # configuration down to the entry, so the entry belongs to it
  # when no segment of the path before the last is of `type`.
  # Segments of other integrations and systems do not count. A
  # colmena configuration builds its nodes from the NixOS
  # configurations that belong to it in this sense:
  # `belongsHere "nixos"` keeps a NixOS configuration nested in a disk layout or a
  # structural group and leaves out a NixOS configuration nested
  # in a node.
  belongsHere = type: entry: !(builtins.any (segment: segment.type == type) (init entry.path));

  # The nearest configuration above `manifest` whose integration is
  # one of `types`, null when there is none. The manifest records
  # the nearest ancestor of each integration; of those, the nearest
  # is the ancestor with the most ancestors itself. A home-manager
  # configuration finds its parent NixOS, nix-darwin, or
  # system-manager configuration this way.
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

  # The nearest configuration above `manifest` that has an
  # activation (`mkModuleConfiguration`'s `activation`), as its
  # childless manifest, or null when there is none. A home-manager
  # configuration nested in a NixOS configuration finds the NixOS
  # configuration. An nvf configuration nested in that home-manager
  # configuration finds the home-manager configuration.
  activatingAncestorOf =
    manifest:
    let
      found = builtins.filter (ancestor: (ancestor.activation or null) != null) (
        manifest.ancestors or [ ]
      );
    in
    if found == [ ] then null else last found;

  # The `activation` of a NixOS, nix-darwin or system-manager
  # configuration. Its identity is its system, `toplevel`. The
  # identity is null for a configuration whose outputs hold no system.
  # Its marker is a file under `/etc`, which the module
  # `activation-marker` of its class writes. The nixos-minimal
  # integration passes no activation, as it builds no system. A
  # nixos-minimal configuration therefore activates no home-manager
  # or hjem configuration nested in it.
  #
  # Such a configuration is activated on the computer it describes.
  # A NixOS configuration nested in another NixOS configuration, such as an image,
  # is applied on a different computer than the configuration above,
  # and the marker under `/etc` that it finds there is the marker it
  # wrote, so it checks nothing above it: `standsAlone`.
  systemConfigurationActivation = {
    standsAlone = true;
    identity =
      manifest: if (manifest.outputs or { }) ? toplevel then manifest.outputs.toplevel.outPath else null;
    marker = _manifest: "/etc/caisson/marker.json";
  };

  # The file name of the marker of a configuration activated for a
  # user: the integration and the attribute name of the configuration
  # (`alice` for `caisson.children.home-manager.alice`), with the characters the shell would read inside double
  # quotes, and the path separator, replaced.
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

  # What the activation of the configuration of `manifest` writes
  # into its marker: the digest of the identity in the result of its
  # childless evaluation (`digestOf`). `path` is the shell text of the path of
  # the marker. Null when the configuration has no activation or no
  # identity.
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

  # The profiles of the configuration of `manifest` that a switch of
  # the NixOS or nix-darwin configuration above sets,
  # `setBy = "systemConfiguration"` in its profile adapter (`profileAdapter` of
  # `activation`), by profile name. Each is the digest of the store
  # path the profile holds once the configuration is applied
  # (`digestOf`). The marker of the configuration above records
  # these digests for each configuration whose profiles it sets, and
  # the drift check of the configuration compares them
  # (`driftCheckOf`). Empty for a configuration without a profile
  # adapter, or whose profiles the configuration above does not set.
  profilesSetBySystemConfiguration =
    manifest:
    let
      adapter = (manifest.activation or { }).profileAdapter or null;
      profiles = if adapter == null then { } else (adapter manifest).profiles;
    in
    builtins.mapAttrs (_: profile: digestOf (toString profile.holds)) (
      final.filterAttrs (_: profile: profile.setBy == "systemConfiguration") profiles
    );

  # True when `entry`, an entry of `caisson.exports.configurations`
  # of the configuration of `manifest`, is activated by that
  # configuration: the entry has an activation, and the
  # configuration is the nearest one above it that has an
  # activation.
  activatedByOf =
    manifest: entry:
    let
      ancestor = activatingAncestorOf entry.manifest;
    in
    (entry.manifest.activation or null) != null
    && !(entry.manifest.activation.standsAlone or false)
    && ancestor != null
    && placeOf ancestor == placeOf manifest;

  # The configurations above the configuration of `manifest` that
  # its standalone activation checks for drift, nearest first.
  #
  # An activation that starts at a configuration also activates the
  # configurations nested in it, and those check nothing: they are
  # part of the same activation. The configurations above it are not
  # activated, and each of them can hold another version than the
  # source this configuration was built from. A configuration reads
  # more than its parent: `caisson.forChildren` of any configuration
  # above it adds to it, so a configuration two levels up can change
  # it without changing its parent. The check therefore covers each
  # configuration with an activation above it, and not only the
  # nearest. It stops at the first that stands alone, such as a NixOS
  # configuration, which is applied on the computer it describes;
  # what is above that one is applied on another computer.
  #
  # Empty for a configuration that has no activation, stands alone,
  # or cannot be activated apart from the configurations above it
  # (`activatedApartOf`): then only an activation that starts above
  # it activates it, and there is nothing to check.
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

  # True when the configuration of `manifest` can be activated apart
  # from the configurations above it: the caisson top publishes it,
  # and with it its standalone activation, which every integration
  # with an activation publishes beside what it publishes of the
  # configuration (`homeConfigurations.<name>.activationPackage`,
  # `hjemConfigurations.<name>.caisson.activationPackage`, and
  # `activationPackage` of an nvf, nixvim, or nemacs configuration).
  #
  # The configuration is published under a name (`exportsOf`), and
  # the caisson top publishes the configurations exported to it. A
  # caisson top does so when it is not published under a name
  # itself, as a structural or flake-parts configuration. A caisson
  # top that is, such as a NixOS or a hjem configuration, publishes
  # its evaluated configuration and none of the configurations
  # nested in it.
  #
  # The `exported` selectors of the configurations above are not
  # read here, so a configuration that a selector leaves out on the
  # way up counts as published.
  activatedApartOf =
    manifest:
    let
      # The configurations above, from the caisson top down: the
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

  # True when `entry`, an entry of `caisson.exports.configurations`
  # of the configuration of `manifest`, checks the marker of that
  # configuration when it is activated on its own: the configuration
  # is one of those the standalone activation of the entry checks
  # (`checkedAncestorsOf`).
  checksMarkerOf =
    manifest: entry:
    builtins.any (ancestor: placeOf ancestor == placeOf manifest) (checkedAncestorsOf entry.manifest);

  # Where a configuration is in the tree of configurations: the integration and the name
  # of each configuration from the caisson top down to it, the nodes of the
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

  # The shell text with which the standalone activation of the
  # configuration of `manifest` checks for drift: for each
  # configuration above it that the activation does not activate
  # (`checkedAncestorsOf`), it compares the marker of that
  # configuration against the identity of that configuration as this
  # configuration was built for it, and prints a warning to standard
  # error when the marker is missing or names another identity. It
  # does not stop the activation. Empty when there is no such
  # configuration with an identity. `jq` is the path of a jq
  # executable, and `optionText` names the option that turns the
  # warning off, for the message.
  #
  # The activation that a configuration above runs as part of its
  # own activation holds no check: it activates this configuration
  # in the version it was built with.
  #
  # `profiles` are the profiles of this configuration that a switch
  # of the configuration above sets (`profilesSetBySystemConfiguration`),
  # the NixOS, nix-darwin, or system-manager configuration that
  # stands alone. The identity of the configuration above leaves out
  # its child configurations, so the identity is the same when this
  # configuration changes. For each such profile, the check also
  # compares the digest that the marker of the configuration above
  # records for this configuration with the digest of what the
  # profile holds in this configuration, and prints a warning when
  # they differ: then this configuration was built from another
  # version than the switch applied, and the profile holds what the
  # switch applied.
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

  # The standalone activation of a configuration: `package`, the
  # activation of the configuration without a check, with
  # `activate` replaced by a program that runs
  # `check` and then `activate` of `package` with the same
  # arguments. `check` is the text of the drift check
  # (`driftCheckOf`). The other entries of `package` are links to
  # those of `package`, so a tool that reads more than `activate`
  # finds them. `package` itself when `check` is empty, so a
  # configuration with nothing above it to check has one activation.
  # `activate` of the standalone activation is its `passthru`
  # attribute `activate`, whose `text` is the program.
  #
  # `omit` names entries of `package` the standalone activation
  # leaves out. `arguments` is shell text that the program runs
  # after `check` and before `activate` of `package`, which can
  # change the arguments with `set --`.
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
          for entry in ${package}/*; do
            ln -s "$entry" "$out/$(basename "$entry")"
          done
          rm -f $out/activate ${
            final.concatMapStringsSep " " (entry: "\"$out\"/${final.escapeShellArg entry}") omit
          }
          ln -s ${activate} $out/activate
        '';

  # The attribute name of a configuration, with the characters
  # the shell would read inside double quotes, and the path
  # separator, replaced, for use in a path.
  safeName =
    name:
    builtins.replaceStrings [ "/" "\"" "$" "`" "\\" ] [ "_" "_" "_" "_" "_" ] (
      if name == null then "default" else name
    );

  # A configuration that is a program a person runs, such as a
  # Neovim, kept in a separate Nix profile, the way a home-manager
  # configuration keeps its generations in the home-manager profile.
  #
  # `activationPackage` holds `activate`, which points the profile at
  # `package` with `nix build --profile`, which also makes the
  # profile a garbage-collector root. When the profile already
  # points at `package`, it changes nothing, so activating the same
  # generation again adds no generation to the profile. When the
  # profile has a `share/fonts` directory, `activate` refreshes the
  # fontconfig cache of it after a switch: every store directory has
  # the same modification time, so fontconfig keeps trusting the cache
  # of the directory that the profile held before, and lists no font
  # of the new one.
  #
  # Where the profile is depends on the configuration above. Nested
  # in a NixOS, nix-darwin, or system-manager configuration, it is a
  # profile of the system, `/nix/var/nix/profiles/caisson/<kind>/<name>`,
  # which that configuration activates as root. Nested in a home-manager configuration or a hjem
  # configuration, or as a caisson top, it is a profile of the user,
  # `$HOME/.local/state/caisson/profiles/<kind>/<name>`. The path
  # names `$HOME` and not `$XDG_STATE_HOME`: the units of a NixOS
  # configuration run without `$XDG_STATE_HOME`, and a shell may set it, and the
  # profile must be the same file for both. The
  # configuration above activates it each time it is activated
  # itself, so activating the configuration above puts the profile
  # back to what that configuration declares.
  #
  # `standaloneActivationPackage` is the activation of the profile on
  # its own (`standaloneActivationOf`): it checks for drift against
  # the configurations above (`driftCheckOf`, when `warn`), and
  # then runs `activate` of `activationPackage`. The configuration
  # above runs `activationPackage`, which checks nothing.
  #
  # `profile` is what the configuration above reads from the
  # manifest: the shell text of the path of the profile, whether it
  # is a profile of the system or of the user, and the `package` the
  # profile points at. The configuration above adds the `bin`
  # directory of the profile to the `PATH` of its shells, so every
  # program of the package is there.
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

  # The entries of `caisson.exports.configurations` of the
  # configuration of `manifest` that it activates as profiles
  # (`profileOf`): those with a `profile`, evaluated for the system
  # of the configuration, whose nearest configuration above with an
  # activation is this configuration. A home-manager configuration
  # nested in this configuration activates the profiles nested in
  # that home-manager configuration, so those profiles are left out.
  profilesActivatedBy =
    manifest: configurations:
    builtins.filter (
      entry:
      (entry.manifest.outputs or { }) ? profile
      && (entry.manifest.system or null) == (manifest.system or null)
      && activatedByOf manifest entry
    ) configurations;

  # The assertion with which a configuration refuses `profiles`, the
  # entries it activates (`profilesActivatedBy`), when more than one
  # of them has the same profile path. The path of a profile is made
  # of its kind and its name (`profileOf`), so two configurations of
  # the same kind and name nested at different places under the
  # configuration of `manifest` would share the profile and its unit.
  # `what` names that configuration in the message, which lists each
  # such path with the places of the configurations that share it,
  # from below that configuration and without the nodes of the
  # systems.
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

  # The fontconfig directory entries for the profiles in `paths`, the
  # paths of the profiles as shell text that may name `$HOME`: an
  # entry for the `share/fonts` directory of each, with `~` written
  # for `$HOME`, which fontconfig expands. A profile with no such
  # directory adds no font, and fontconfig ignores the entry.
  profileFontDirsOf =
    paths:
    builtins.concatStringsSep "" (
      builtins.map (
        path: "<dir>${builtins.replaceStrings [ "$HOME" ] [ "~" ] path}/share/fonts</dir>\n"
      ) paths
    );

  # The same entries as a fontconfig file, for a configuration that
  # has no option for them.
  profileFontsConfOf = paths: ''
    <?xml version="1.0"?>
    <!DOCTYPE fontconfig SYSTEM "urn:fontconfig:fonts.dtd">
    <fontconfig>
    ${profileFontDirsOf paths}</fontconfig>
  '';
}
