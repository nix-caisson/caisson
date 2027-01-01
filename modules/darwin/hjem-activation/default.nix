# SPDX-License-Identifier: MIT
#
# A darwin module with which a nix-darwin configuration activates the
# hjem configurations nested in that nix-darwin configuration.
#
# Activating a hjem configuration means applying its manifest with
# hjem's CLI. hjem has a nix-darwin module that does this for the users
# it embeds, with a launchd agent, `org.hjem.activate`, that applies the
# manifest of the user it runs for and keeps the state in
# `~/Library/Application Support/Hjem`, and restarts the agent of each
# user from the activation script of the nix-darwin configuration, with
# `launchctl kickstart`. caisson does not use that nix-darwin module,
# and this module writes the same agent and script. For a user who is
# logged in when the nix-darwin configuration is activated, it applies the files in the activation
# itself and loads the agent of the new generation into the session of
# the user (`reload` below).
#
# hjem's nix-darwin module declares the agent in `launchd.user.agents`,
# which nix-darwin installs for `system.primaryUser` alone. This module
# declares it in `launchd.agents`, which nix-darwin installs in
# `/Library/LaunchAgents`, where launchd loads it for every user who
# logs in, so each hjem user gets the agent, and the nix-darwin
# configuration needs no primary user for it. The agent exits for a user no hjem configuration
# here names.
#
# The module also writes hjem's second agent, `org.nix.link-nix-apps`,
# which links the applications of the packages of the user into
# `~/Applications/Nix User Apps`, adds each user's `packages` to
# `users.users.<user>.packages`, and keeps each user's
# `extraDependencies` in the system, in `/etc/hjem/extra-dependencies`,
# as hjem's nix-darwin module does. It refuses, with an assertion that
# names the hjem configuration and the user, a hjem configuration whose
# user has no account in `users.users` of the nix-darwin configuration,
# or an account that sets no home directory.
#
# The module activates the enabled hjem configurations that this
# nix-darwin configuration exports. When a NixOS, nix-darwin, or
# system-manager configuration is nested in this nix-darwin
# configuration, the hjem configurations nested in that inner
# configuration are left out. Hjem configurations evaluated for another
# system are left out too. caisson's `default` darwin module imports this module.
#
# The module takes the hjem configurations from the result of the full
# evaluation of the nix-darwin configuration; in the childless evaluation it defines
# nothing.
{ closure-lib, ... }:
{
  config,
  lib,
  pkgs,
  ...
}:
let
  inherit (lib.caisson) evalManifest;

  isActivatedHere =
    entry:
    entry.manifest.type == "hjem"
    && !(builtins.any (
      segment:
      builtins.elem segment.type [
        "nixos"
        "nix-darwin"
        "system-manager"
      ]
    ) (lib.lists.init entry.path))
    && entry.manifest.system == evalManifest.system;

  users =
    builtins.map
      (entry: {
        # The attribute name of the hjem configuration in its parent,
        # such as `alice` in `caisson.children.hjem.alice`, for the
        # messages.
        name = entry.manifest.name or entry.manifest.value.config.user;
        inherit (entry.manifest.value.config) user packages extraDependencies;
        inherit (entry.manifest.outputs) manifestFile cli;
      })
      (
        builtins.filter (entry: isActivatedHere entry && entry.manifest.value.config.enable) (
          config.caisson.exports.configurations
        )
      );

  newManifests = pkgs.linkFarm "hjem-manifests" (
    builtins.map (user: {
      name = "manifest-${user.user}.json";
      path = user.manifestFile;
    }) users
  );

  # The prefix hjem's CLI gives the backup of a file it replaces, the
  # default of hjem's nix-darwin module.
  prefix = ".backup-";

  # The agent sets `hjem` to the CLI of the configuration of the user it
  # runs for, and exits for any other user.
  selectUser = ''
    case "$USER" in
      ${lib.concatMapStrings (user: ''
        ${lib.escapeShellArg user.user}) hjem=${lib.getExe user.cli} ;;
      '') users}
      *) exit 0 ;;
    esac
  '';

  # The start of the applications agent, which runs no hjem CLI: it
  # exits for a user no hjem configuration here names.
  requireUser = ''
    case "$USER" in
      ${lib.concatMapStringsSep " | " (user: lib.escapeShellArg user.user) users}) ;;
      *) exit 0 ;;
    esac
  '';

  activateLabel = "org.hjem.activate";
  appsLabel = "org.nix.link-nix-apps";

  # The program of the activation agent: it applies the manifest of the
  # user it runs as.
  activateProgram = lib.getExe (
    pkgs.writeShellApplication {
      name = "hjem-activate";
      runtimeInputs = [ pkgs.coreutils-full ];
      text = ''
        set -euo pipefail

        USER="$(id -un)"
        ${selectUser}
        NEW="${newManifests}/manifest-''${USER}.json"

        if [ ! -f "$NEW" ]; then
          exit 0
        fi

        STATE_DIR="$HOME/Library/Application Support/Hjem"
        mkdir -p "$STATE_DIR"
        CUR="$STATE_DIR/manifest.json"

        "$hjem" internal activate \
          --manifest "$NEW" \
          --state "$CUR" \
          --actions-file "$STATE_DIR/actions.json" \
          --prefix "${prefix}"
      '';
    }
  );

  # The program of the applications agent.
  appsProgram = lib.getExe (
    pkgs.writeShellApplication {
      name = "link-nix-apps";
      runtimeInputs = with pkgs; [
        coreutils-full
        findutils
        gnugrep
        nix
      ];
      text = ''
        set -euo pipefail

        USER="$(id -un)"
        ${requireUser}
        GROUP="$(id -gn)"
        DEST="$HOME/Applications/Nix User Apps"
        PROFILE="/etc/profiles/per-user/$USER"

        install -d -m 0755 -o "$USER" -g "$GROUP" "$DEST"

        desired="$(mktemp -t desired-apps.XXXXXX)"
        trap 'rm -f "$desired"' EXIT

        nix-store -qR "$PROFILE" | while IFS= read -r p; do
          apps="$p/Applications"
          if [ -d "$apps" ]; then
            find "$apps" -maxdepth 1 -type d -name "*.app" -print0 \
            | while IFS= read -r -d "" app; do
                bname="$(basename "$app")"
                echo "$bname" >> "$desired"
                ln -sfn "$app" "$DEST/$bname"
              done
          fi
        done

        sort -u "$desired" -o "$desired"

        find "$DEST" -maxdepth 1 -type l -name "*.app" -print0 \
        | while IFS= read -r -d "" link; do
            name="$(basename "$link")"
            if ! grep -Fxq "$name" "$desired"; then
              rm -f "$link"
            fi
          done

        # Remove broken links
        find "$DEST" -maxdepth 1 -type l -name "*.app" -print0 \
          | xargs -0 -I {} bash -c '[[ -e "{}" ]] || rm -f "{}"'
      '';
    }
  );

  # The activation step that applies an agent of each hjem user who has
  # a session, and loads the agent of this generation into the session.
  #
  # nix-darwin installs the agents in `/Library/LaunchAgents` and loads
  # them as root, which loads them into no session: launchd loads an
  # agent there into a session when its user logs in. A user who is
  # logged in when the nix-darwin configuration is activated therefore has the agent of
  # the generation that was current at the login, or none, and
  # restarting it would apply the files of that generation. So for each
  # hjem user with a session, the step removes the agent from the
  # session, runs the program of this generation as the user, which
  # applies the files before the step returns, and loads the agent of
  # this generation into the session, where it runs again at the next
  # login. A user without a session gets the agent at the next login.
  reload =
    label: program:
    lib.concatMapStringsSep "\n" (user: ''
      if uid="$(${lib.getExe' pkgs.coreutils-full "id"} -u ${lib.escapeShellArg user.user} 2>/dev/null)" \
        && /bin/launchctl print "gui/''${uid}" > /dev/null 2>&1; then
        /bin/launchctl bootout "gui/''${uid}/${label}" 2>/dev/null || true
        /bin/launchctl asuser "$uid" /usr/bin/sudo -u ${lib.escapeShellArg user.user} --set-home ${program} \
          || echo "caisson: the agent ${label} failed for ${user.user}" >&2
        /bin/launchctl bootstrap "gui/''${uid}" /Library/LaunchAgents/${label}.plist 2>/dev/null || true
      fi
    '') users;

  names = builtins.map (user: user.user) users;
  repeated = lib.lists.unique (
    builtins.filter (name: lib.lists.count (other: other == name) names > 1) names
  );

  # The accounts this nix-darwin configuration declares, taken from the
  # result of its childless evaluation: this module adds the packages
  # of each user to `users.users`, so the full evaluation result has an
  # entry for every user it activates.
  declaredAccounts = evalManifest.childlessManifest.value.config.users.users or { };

  # The hjem configurations whose user has no account here, and those
  # whose account sets no home directory, which nix-darwin leaves at
  # `null` until the nix-darwin configuration sets it.
  withoutAccount = builtins.filter (user: !(declaredAccounts ? ${user.user})) users;
  withoutHomeDirectory = builtins.filter (
    user: declaredAccounts ? ${user.user} && declaredAccounts.${user.user}.home == null
  ) users;
  showUsers = lib.concatMapStringsSep ", " (
    user: "the hjem configuration `${user.name}`, `${user.user}`"
  );

  # The name of this module, which opens each refusal.
  context = "caisson's `hjem-activation` nix-darwin module";
in
{
  # The module uses `config.caisson.exports.configurations`. The core
  # module declares that option.
  imports = [ closure-lib.caisson.modules.darwin.core ];

  config = lib.mkIf (!evalManifest.childless && users != [ ]) {
    assertions = [
      {
        assertion = repeated == [ ];
        message = "${context}: this nix-darwin configuration activates more than one hjem configuration for ${lib.concatStringsSep ", " repeated}.";
      }
      {
        assertion = withoutAccount == [ ];
        message = "${context}: this nix-darwin configuration has no account in `users.users` for the user of ${showUsers withoutAccount}.";
      }
      {
        assertion = withoutHomeDirectory == [ ];
        message = "${context}: this nix-darwin configuration sets no home directory in `users.users.<user>.home`, which nix-darwin leaves at `null`, for the user of ${showUsers withoutHomeDirectory}.";
      }
    ];

    users.users = builtins.listToAttrs (
      builtins.map (user: {
        name = user.user;
        value.packages = user.packages;
      }) users
    );

    # nix-darwin has no `system.extraDependencies`; hjem's nix-darwin
    # module keeps the dependencies in the system this way.
    environment.etc."hjem/extra-dependencies".text = lib.concatLines (
      builtins.concatMap (user: builtins.map (path: "${path}") user.extraDependencies) users
    );

    launchd.agents = {
      hjem-activate.serviceConfig = {
        Program = activateProgram;
        Label = activateLabel;
        RunAtLoad = true;
        StandardOutPath = "/var/tmp/hjem-activate.out";
        StandardErrorPath = "/var/tmp/hjem-activate.err";
      };

      link-nix-apps.serviceConfig = {
        Program = appsProgram;
        Label = appsLabel;
        RunAtLoad = true;
        StandardOutPath = "/var/tmp/link-nix-apps.out";
        StandardErrorPath = "/var/tmp/link-nix-apps.err";
      };
    };

    # The step runs in `postActivation`, after nix-darwin's `launchd`
    # step installs the agents of the new generation. nix-darwin runs a
    # fixed list of activation steps; hjem's nix-darwin module restarts
    # the activation agent from a step of another name, which nix-darwin
    # does not run, and the applications agent from `applications`,
    # which runs before the agents are installed. `mkBefore` places the
    # step before the step of the module `profile-activation`, which
    # activates the profiles nested in the hjem configurations once their
    # files are applied.
    system.activationScripts.postActivation.text = lib.mkBefore ''
      ${reload activateLabel activateProgram}
      ${reload appsLabel appsProgram}
    '';
  };
}
