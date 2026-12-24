# SPDX-License-Identifier: MIT
#
# A home-manager module with which a home-manager configuration
# activates the profiles nested in the home-manager configuration: the
# configurations that
# are programs a person runs, such as an nvf or nixvim Neovim or a
# nemacs Emacs, each kept in a separate Nix profile, here a profile of
# the user, `$HOME/.local/state/caisson/profiles/<kind>/<name>`
# (`lib.caisson.integrations.profileOf`).
#
# A step of the activation of the home-manager configuration runs
# `activate` of each, after the files of the home-manager configuration
# are linked and the home-manager configuration has recorded what it
# applied. So `home-manager switch` puts each profile back to what the
# home-manager configuration declares, and so does the NixOS
# configuration above when it activates the home-manager configuration,
# at a switch of the NixOS configuration and at boot.
#
# The `bin` directory of each profile is added to `home.sessionPath`,
# by the path of the profile, so a switch of the profile changes the
# programs of every shell that starts afterwards. The `share/fonts`
# directory of each profile is a fontconfig directory, by the path of
# the profile, in a file of `~/.config/fontconfig/conf.d`, so the fonts
# of a profile are the fonts of the programs that start afterwards.
#
# On Linux, the `share` directory of each profile is put in front of
# `XDG_DATA_DIRS`, by the path of the profile, through
# `xdg.systemDirs.data`, which sets the variable for shells and in the
# environment of the user's systemd. A desktop session that starts
# afterwards finds the desktop entries, icons and MIME data of the
# profile there; `man` finds its manual pages through `PATH`. The whole
# `share` directory is listed and not a selection of it, because a
# directory of `XDG_DATA_DIRS` is the base under which programs look
# for `applications`, `icons` and the rest, and the path of the profile
# follows a switch of the profile, which a directory built from parts
# of one package would have to be rebuilt for. A file of the
# home-manager configuration that replaces a file of a profile with
# the same name, such as a desktop entry with another `Exec` line, goes
# under `XDG_DATA_HOME` (`xdg.dataFile`), which comes before every
# directory of `XDG_DATA_DIRS`.
#
# caisson's `default` home-manager module imports this module. It
# defines nothing in the childless evaluation.
{ ... }:
{
  config,
  lib,
  pkgs,
  ...
}:
let
  inherit (lib.caisson) evalManifest;
  selection = lib.caisson.integrations;

  profiles = selection.profilesActivatedBy evalManifest config.caisson.exports.configurations;

  paths = builtins.map (entry: entry.manifest.outputs.profile.path) profiles;
in
{
  config = lib.mkIf (!evalManifest.childless && profiles != [ ]) {
    # The configuration refuses profiles that share a path.
    assertions = [
      (selection.profileClashAssertionOf evalManifest "this home-manager configuration" profiles)
    ];

    home.activation.caissonProfiles =
      lib.hm.dag.entryAfter [ "linkGeneration" "caissonActivationMarker" ]
        (
          lib.concatMapStrings (entry: ''
            run ${entry.manifest.outputs.activationPackage}/activate
          '') profiles
        );

    home.sessionPath = builtins.map (path: "${path}/bin") paths;

    xdg.configFile."fontconfig/conf.d/60-caisson-profiles.conf".text =
      selection.profileFontsConfOf paths;

    # An assertion of home-manager refuses `xdg.systemDirs` on a system
    # other than Linux.
    xdg.systemDirs.data = lib.mkIf pkgs.stdenv.hostPlatform.isLinux (
      builtins.map (path: "${path}/share") paths
    );
  };
}
