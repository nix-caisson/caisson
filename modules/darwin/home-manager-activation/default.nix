# SPDX-License-Identifier: MIT
#
# A darwin module with which a nix-darwin configuration activates the
# home-manager configurations nested in that nix-darwin configuration.
#
# Activating a home-manager configuration means running the `activate`
# script of its activation package as the user of the home-manager
# configuration. home-manager has a nix-darwin module that does this
# for the home-manager configurations it embeds: a step of the
# `postActivation` script of the nix-darwin configuration runs `activate` for each
# home-manager configuration, as its user, through `launchctl asuser`
# and `sudo`. caisson does not use that nix-darwin module. A
# home-manager configuration nested in a nix-darwin configuration is
# a caisson configuration, and this module adds the same step, so that
# `darwin-rebuild switch` also applies the home-manager configurations.
#
# caisson's `default` darwin module imports this module. A nix-darwin
# configuration that passes `moduleImports` selects its modules
# itself, and then its home-manager configurations are activated only
# if it lists this module.
#
# The module activates the home-manager configurations that this
# nix-darwin configuration exports. When a NixOS, nix-darwin, or
# system-manager configuration is nested in this nix-darwin
# configuration, the home-manager configurations nested in that inner
# configuration are left out. Home-manager configurations evaluated for
# another system are left out too. It expects the nix-darwin configuration to declare the account of the
# user of each home-manager configuration in `users.users`, as
# home-manager's nix-darwin module does. It refuses a home-manager
# configuration whose user has no account, and a home-manager
# configuration whose user's account sets no home directory.
#
# The step runs `activate` with no driver version, as caisson's NixOS
# activation does: the script also updates the home-manager profile of
# the user, so the user can run `home-manager switch` on the same
# profile. home-manager's nix-darwin module passes `--driver-version 1`,
# which leaves the profile alone.
#
# The module takes the home-manager configurations from the result of
# the full evaluation of the nix-darwin configuration, so in the
# childless evaluation it defines nothing.
{ closure-lib, ... }:
{
  config,
  lib,
  pkgs,
  ...
}:
let
  inherit (lib.caisson) evalManifest;

  context = "caisson's `home-manager-activation` nix-darwin module";

  # True for an entry this nix-darwin configuration activates. `entry.path` is the path
  # from this nix-darwin configuration to the configuration of the entry, a
  # list of `{ type, name }` segments.
  isActivatedHere =
    entry:
    let
      above = lib.lists.init entry.path;
    in
    entry.manifest.type == "home-manager"
    && !(builtins.any (
      segment:
      builtins.elem segment.type [
        "nixos"
        "nix-darwin"
        "system-manager"
      ]
    ) above)
    && entry.manifest.system == evalManifest.system;

  homeManagerConfigurations = builtins.map (entry: {
    # The name the home-manager configuration is published under, for
    # messages.
    name = entry.manifest.name;
    inherit (entry.value.config.home) username;
    inherit (entry.manifest.outputs) activationPackage;
  }) (builtins.filter isActivatedHere config.caisson.exports.configurations);

  # The accounts in the result of the childless evaluation of this
  # nix-darwin configuration. The accounts of the full evaluation include
  # the entries the hjem-activation module adds to `users.users`, so they
  # cannot say which accounts the nix-darwin configuration declares.
  declaredAccounts = evalManifest.childlessManifest.value.config.users.users or { };

  withoutAccount = builtins.filter (
    homeManagerConfiguration: !(declaredAccounts ? ${homeManagerConfiguration.username})
  ) homeManagerConfigurations;

  # nix-darwin leaves the home directory of an account at `null` until
  # the nix-darwin configuration sets it, and a home-manager configuration needs a home directory.
  withoutHomeDirectory = builtins.filter (
    homeManagerConfiguration:
    declaredAccounts ? ${homeManagerConfiguration.username}
    && declaredAccounts.${homeManagerConfiguration.username}.home == null
  ) homeManagerConfigurations;

  usernames = builtins.map (
    homeManagerConfiguration: homeManagerConfiguration.username
  ) homeManagerConfigurations;
  repeated = lib.lists.unique (
    builtins.filter (username: lib.lists.count (other: other == username) usernames > 1) usernames
  );

  # The step for a home-manager configuration: the step that the
  # nix-darwin module of home-manager writes, with `DRY_RUN` passed on
  # when the nix-darwin configuration is activated dry.
  stepOf = homeManagerConfiguration: ''
    echo Activating home-manager configuration for ${homeManagerConfiguration.username} >&2
    hmDryRunArgs=()
    hmParentArgs="$(ps -p "$PPID" -ww -o args= || true)"
    if [[ -v DRY_RUN || "$hmParentArgs" == *" --dry-run"* ]]; then
      hmDryRunArgs=(env DRY_RUN=1)
    fi
    launchctl asuser "$(id -u ${homeManagerConfiguration.username})" sudo -u ${homeManagerConfiguration.username} --set-home "''${hmDryRunArgs[@]}" ${pkgs.writeShellScript "activation-${homeManagerConfiguration.username}" ''
      exec ${homeManagerConfiguration.activationPackage}/activate >&2
    ''}
  '';
in
{
  # The module uses `config.caisson.exports.configurations`. The core
  # module declares that option.
  imports = [ closure-lib.caisson.modules.darwin.core ];

  config = lib.mkIf (!evalManifest.childless && homeManagerConfigurations != [ ]) {
    assertions = [
      {
        assertion = withoutAccount == [ ];
        message = ''
          ${context}: this nix-darwin configuration has a home-manager configuration whose user has no account in `users.users`.
          ${lib.concatMapStringsSep "\n" (
            homeManagerConfiguration:
            "  the home-manager configuration `${homeManagerConfiguration.name}` is for the user `${homeManagerConfiguration.username}`"
          ) withoutAccount}
          Declare the account in `users.users`, or check `home.username` of the home-manager configuration.
        '';
      }
      {
        assertion = withoutHomeDirectory == [ ];
        message = ''
          ${context}: this nix-darwin configuration has a home-manager configuration whose user's account sets no home directory.
          ${lib.concatMapStringsSep "\n" (
            homeManagerConfiguration:
            "  the home-manager configuration `${homeManagerConfiguration.name}` is for the user `${homeManagerConfiguration.username}`"
          ) withoutHomeDirectory}
          Set `users.users.<user>.home`, which nix-darwin leaves at `null`.
        '';
      }
      {
        assertion = repeated == [ ];
        message = ''
          ${context}: this nix-darwin configuration activates more than one home-manager configuration for the same user.
          ${lib.concatMapStringsSep "\n" (
            username:
            "  ${username}: ${
                lib.concatStringsSep ", " (
                  builtins.map (homeManagerConfiguration: homeManagerConfiguration.name) (
                    builtins.filter (
                      homeManagerConfiguration: homeManagerConfiguration.username == username
                    ) homeManagerConfigurations
                  )
                )
              }"
          ) repeated}
          Set a different `home.username` in one of them, or leave one out with `caisson.exported.home-manager`.
        '';
      }
    ];

    system.activationScripts.postActivation.text =
      lib.concatMapStringsSep "\n" stepOf
        homeManagerConfigurations;
  };
}
