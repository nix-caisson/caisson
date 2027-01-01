# SPDX-License-Identifier: MIT
#
# A home-manager module for a home-manager configuration that is
# nested in a nix-darwin configuration. It sets the options of the
# home-manager configuration that come from the nix-darwin
# configuration, as home-manager's nix-darwin module does for the
# home-manager configurations it embeds: the home directory and the user
# ID from the account the nix-darwin configuration declares, and the Nix
# the nix-darwin configuration runs. caisson does not use that
# nix-darwin module.
#
# A nix-darwin configuration adds this module to the modules that the
# home-manager configurations declared in it import by default, through
# structural configurations and not through a NixOS or system-manager
# configuration. caisson's `default` darwin module does that, through
# `caisson.forDirectChildren`. A home-manager configuration that passes
# `moduleImports` selects its modules itself, and gets this module only
# if it lists it.
#
# The module reads the nearest NixOS, nix-darwin, or system-manager
# configuration above the home-manager configuration through its
# manifest, as the activation of the home-manager configuration finds
# it. It sets its options only when that configuration is a nix-darwin
# configuration.
{ ... }:
# `lib` is the library of the home-manager configuration, and `config`
# holds the evaluated options of the home-manager configuration.
{
  lib,
  config,
  options,
  ...
}:
let
  # The nearest NixOS, nix-darwin, or system-manager configuration above
  # the home-manager configuration, and whether it is a nix-darwin
  # configuration.
  parent = lib.caisson.integrations.nearestOf [
    "nixos"
    "nix-darwin"
    "system-manager"
  ] lib.caisson.evalManifest;
  onDarwin = parent != null && parent.type == "nix-darwin";

  # The evaluated options of that nix-darwin configuration. They come
  # from the result of the childless evaluation of the nix-darwin
  # configuration, which leaves out the configurations nested in the
  # nix-darwin configuration.
  parentConfig = parent.value.config;

  # The account of the user of the home-manager configuration, when the
  # nix-darwin configuration declares one.
  account = parentConfig.users.users.${config.home.username} or null;

  # nix-darwin can declare `uid` without a value, so it is read with
  # `tryEval`, as home-manager's nix-darwin module reads it.
  uid = if account == null then null else builtins.tryEval account.uid;

  # Why the nix-darwin configuration gives the home-manager
  # configuration no home directory, or null when it gives one.
  # nix-darwin leaves `home` at `null` until the nix-darwin
  # configuration sets it.
  missing =
    if account == null then
      "declares no account for the user `${config.home.username}` in `users.users`"
    else if account.home == null then
      "sets no home directory in `users.users.${config.home.username}.home`, which nix-darwin leaves at `null`"
    else
      null;

  # The name of this module, which opens its refusal.
  context = "caisson's `darwin-parent` home-manager module";
in
{
  config = lib.mkIf onDarwin (
    lib.mkMerge [
      {
        # home-manager reads this option to tell that the home-manager
        # configuration is activated by its parent configuration.
        # `externalPackageInstall` stays false, so the activation
        # of the home-manager configuration installs the packages of the
        # home-manager configuration.
        submoduleSupport.enable = true;

        nix.enable = parentConfig.nix.enable;
        nix.package = lib.mkIf parentConfig.nix.enable parentConfig.nix.package;
      }

      (lib.mkIf (missing == null) {
        home.homeDirectory = account.home;
      })
      (lib.mkIf (account != null) {
        home.uid = lib.mkIf (uid.success && uid.value != null) uid.value;
      })

      # When the nix-darwin configuration gives no home directory, reading
      # the home directory fails with a message that says why.
      # home-manager reads it while it checks the assertions of the
      # home-manager configuration, before the activation module of the
      # nix-darwin configuration can refuse
      # the home-manager configuration. A home-manager configuration that
      # sets its home directory itself replaces this default, and the
      # activation module refuses that home-manager configuration.
      (lib.mkIf (missing != null) {
        home.homeDirectory = lib.mkDefault (
          throw "${context}: the home-manager configuration of `${config.home.username}` is nested in a nix-darwin configuration that ${missing}."
        );
      })

      # home-manager leaves its command-line program out of a
      # home-manager configuration that has `submoduleSupport.enable` set.
      # The program is how the user activates the home-manager
      # configuration by hand, with `home-manager switch`, so it is put
      # back. A home-manager configuration evaluated with home-manager's
      # minimal module list has the program only where it imports
      # `programs/home-manager.nix`.
      (lib.mkIf (options.programs ? home-manager && config.programs.home-manager.enable) {
        home.packages = [ config.programs.home-manager.package ];
      })
    ]
  );
}
