# SPDX-License-Identifier: MIT
#
# A module with which a NixOS or system-manager configuration activates
# the profiles nested in that configuration: the configurations that are programs
# a person runs, such as an nvf or nixvim Neovim, each kept in a
# separate Nix profile (`lib.caisson.integrations.profileOf`).
#
# A profile that is a direct child of the NixOS configuration is a
# profile of the system, `/nix/var/nix/profiles/caisson/<kind>/<name>`.
# The module writes a system unit for each,
# `caisson-profile-<kind>-<name>`, which runs its `activate` as root.
# The unit is wanted by `multi-user.target`, so it runs at boot and
# again when a switch changes it, and the profile is put back to what
# the NixOS configuration declares each time.
#
# A profile nested in a hjem configuration, which is nested in turn in
# the NixOS configuration, is a profile of the hjem user. hjem's activation has no
# step a configuration can add, so the NixOS configuration activates
# it, with a unit `caisson-profile-<user>-<kind>-<name>` that runs as
# the user after `hjem-activate@<user>` has applied the hjem
# configuration. The unit is wanted by `hjem.target` and is part of it.
# systemd starts `hjem.target` at boot, and stops and starts it again at every switch
# (`X-StopOnReconfiguration`, in the module `hjem-activation`), so the
# profile is activated each time the files of the user are applied. A
# profile nested in a home-manager configuration is activated by the
# home-manager configuration.
#
# Each profile of the system is listed in `environment.profiles`, by the
# path of the profile. A NixOS configuration builds from that list the
# session variables of every login: its `bin` directory goes on `PATH`,
# and its `share` directory goes in `XDG_DATA_DIRS`, for the desktop
# entries, icons and MIME data of the profile. system-manager uses
# the list for `NIX_PROFILES` alone, so in a system-manager
# configuration the module puts the `bin` and `share` directories of
# each profile in front of `PATH` and `XDG_DATA_DIRS` itself, in
# `environment.extraInit` for shells and in a file of
# `/etc/environment.d` for the user's systemd, as system-manager does
# for its `/run/system-manager/sw`. A switch of the profile therefore
# changes the programs of every shell that starts afterwards. The `share/fonts`
# directory of each profile is a fontconfig directory, by the path of
# the profile: in `fonts.fontconfig.localConf` of a NixOS configuration,
# and in a file of `/etc/fonts/conf.d` of a system-manager
# configuration.
#
# The module is registered under the `generic` class alone, and the
# `nixos` and `systemManager` modules `default` import it.
# system-manager starts the units wanted by `multi-user.target` with
# `system-manager.target`. It defines nothing in the childless
# evaluation, or in a configuration without systemd options.
{ closure-lib, ... }:
{
  config,
  lib,
  options,
  ...
}:
let
  inherit (lib.caisson) evalManifest;
  selection = lib.caisson.integrations;

  hasUnits = options ? systemd && options.systemd ? services;
  hasProfiles = options ? environment && options.environment ? profiles;
  hasLocalConf =
    options ? fonts && options.fonts ? fontconfig && options.fonts.fontconfig ? localConf;
  hasEtc = options ? environment && options.environment ? etc;

  isSystemManager = (evalManifest.type or null) == "system-manager";

  coreModule =
    if isSystemManager then
      closure-lib.caisson.modules.systemManager.core
    else
      closure-lib.caisson.modules.nixos.core;

  exported = config.caisson.exports.configurations;

  ofSystem = selection.profilesActivatedBy evalManifest exported;

  # The hjem configurations this configuration activates, each with the
  # profiles nested in that hjem configuration. This configuration exports
  # those profiles as well. A hjem configuration that sets `enable` to
  # false is not activated, and neither are its profiles.
  hjemConfigurations =
    builtins.map
      (entry: {
        inherit (entry) manifest;
        inherit (entry.manifest.value.config) user;
        profiles = selection.profilesActivatedBy entry.manifest exported;
      })
      (
        builtins.filter (
          entry:
          entry.manifest.type == "hjem"
          && entry.manifest.value.config.enable
          && selection.activatedByOf evalManifest entry
        ) exported
      );

  # The hjem configurations whose profiles this module writes units for.
  # On system-manager the unit that applies the files of a hjem user also
  # activates these profiles (the module `hjem-activation`), so this
  # module writes no unit for them there.
  hjemUsers = if isSystemManager then [ ] else hjemConfigurations;

  hasAssertions = options ? assertions;

  # The configuration refuses profiles that share a path, among those
  # of the system and among those of each hjem user. A unit and an
  # entry of `environment.profiles` are keyed by that path, so one of
  # them would replace the other.
  kind = if isSystemManager then "system-manager" else "NixOS";
  clashAssertions = [
    (selection.profileClashAssertionOf evalManifest "this ${kind} configuration" ofSystem)
  ]
  ++ builtins.map (
    hjem:
    selection.profileClashAssertionOf hjem.manifest
      "the hjem configuration of `${hjem.user}` in this ${kind} configuration"
      hjem.profiles
  ) hjemConfigurations;

  # The parts of a unit name: the name of a profile has no `/`
  # (`lib.caisson.integrations.safeName`), and a user name is used as
  # the module `hjem-activation` uses it for `hjem-activate@<user>`.
  escape = part: part;

  unitOf =
    {
      entry,
      user ? null,
    }:
    let
      inherit (entry.manifest.outputs) profile activationPackage;
    in
    {
      name =
        if user == null then
          "caisson-profile-${escape profile.kind}-${escape profile.name}"
        else
          "caisson-profile-${escape user}-${escape profile.kind}-${escape profile.name}";
      value = {
        description = "Activate the ${profile.kind} profile ${profile.name}${
          if user == null then "" else " of ${user}"
        }";
        wantedBy = if user == null then [ "multi-user.target" ] else [ "hjem.target" ];
        partOf = if user == null then [ ] else [ "hjem.target" ];
        wants = [ "nix-daemon.socket" ];
        after = [
          "nix-daemon.socket"
        ]
        ++ (if user == null then [ ] else [ "hjem-activate@${escape user}.service" ]);
        # The unit is not stopped when its definition changes; the new
        # generation starts it again, which activates the new profile.
        stopIfChanged = false;
        serviceConfig = {
          Type = "oneshot";
          RemainAfterExit = true;
          ExecStart = "${activationPackage}/activate";
        }
        // (if user == null then { } else { User = user; });
      };
    };

  # The paths of the profiles of the system, whose `bin` directories a
  # shell has on `PATH`.
  paths = builtins.map (entry: entry.manifest.outputs.profile.path) ofSystem;

  # The `bin` and `share` directories of the profiles, in the order of
  # `paths`, followed by the value the variable had before. An unset
  # `XDG_DATA_DIRS` stands for the directories that the XDG Base
  # Directory specification gives for that case.
  pathValue = builtins.concatStringsSep ":" (builtins.map (path: "${path}/bin") paths) + ":\${PATH}";
  dataDirsValue =
    builtins.concatStringsSep ":" (builtins.map (path: "${path}/share") paths)
    + ":\${XDG_DATA_DIRS:-/usr/local/share:/usr/share}";
in
{
  imports = [ coreModule ];

  # `optionalAttrs` and not `mkIf` decides whether each option is
  # defined at all: NixOS refuses a definition, even under `mkIf false`,
  # of an option that no module declares, and the nixos-minimal
  # integration can produce a NixOS configuration without these options.
  config = lib.mkIf (!evalManifest.childless) (
    lib.mkMerge [
      (lib.optionalAttrs hasUnits {
        systemd.services = builtins.listToAttrs (
          builtins.map (entry: unitOf { inherit entry; }) ofSystem
          ++ builtins.concatMap (
            hjem:
            builtins.map (
              entry:
              unitOf {
                inherit entry;
                inherit (hjem) user;
              }
            ) hjem.profiles
          ) hjemUsers
        );
      })
      (lib.optionalAttrs hasAssertions {
        assertions = clashAssertions;
      })
      (lib.optionalAttrs hasProfiles {
        environment.profiles = paths;
      })
      (lib.optionalAttrs isSystemManager {
        environment.extraInit = lib.mkIf (paths != [ ]) ''
          export PATH="${pathValue}"
          export XDG_DATA_DIRS="${dataDirsValue}"
        '';
        environment.etc."environment.d/20-caisson-profiles.conf" = lib.mkIf (paths != [ ]) {
          text = ''
            PATH=${pathValue}
            XDG_DATA_DIRS=${dataDirsValue}
          '';
        };
      })
      (lib.optionalAttrs hasLocalConf {
        fonts.fontconfig.localConf = lib.mkIf (paths != [ ]) (selection.profileFontDirsOf paths);
      })
      (lib.optionalAttrs (hasEtc && !hasLocalConf) {
        environment.etc."fonts/conf.d/60-caisson-profiles.conf" = lib.mkIf (paths != [ ]) {
          text = selection.profileFontsConfOf paths;
        };
      })
    ]
  );
}
