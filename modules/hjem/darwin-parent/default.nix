# SPDX-License-Identifier: MIT
#
# A hjem module for a hjem configuration nested in a nix-darwin
# configuration. It sets the home directory of the user from the
# account the nix-darwin configuration declares, as hjem's nix-darwin
# module does for the users it embeds. The module `hjem-activation` of
# the nix-darwin configuration refuses a user it has no account for, and
# a user whose account sets no home directory, which nix-darwin leaves
# at `null` until the nix-darwin configuration sets it.
#
# caisson does not use hjem's nix-darwin module. A nix-darwin configuration
# adds this module to the modules that the hjem configurations declared
# in it import by default, through structural configurations and not
# through a NixOS or system-manager configuration. caisson's `default`
# darwin module does that, through `caisson.forDirectChildren`. A hjem
# configuration that passes `moduleImports` selects its modules itself,
# and gets this module only if it lists it.
#
# The module gets the nearest NixOS, nix-darwin, or system-manager
# configuration above the hjem configuration through its manifest, as
# the activation of the hjem configuration finds it. It sets
# `directory` only when that configuration is a nix-darwin
# configuration.
{ ... }:
# `lib` is the library of the hjem configuration, and `config` holds its
# evaluated options.
{ lib, config, ... }:
let
  parent = lib.caisson.integrations.nearestOf [
    "nixos"
    "nix-darwin"
    "system-manager"
  ] lib.caisson.evalManifest;
  onDarwin = parent != null && parent.type == "nix-darwin";
  parentConfig = parent.value.config;
  account = parentConfig.users.users.${config.user} or null;
in
{
  # When the nix-darwin configuration gives no home directory, forcing
  # `directory` fails with a message that names the user, in case it is
  # forced before the activation module refuses the hjem configuration.
  config.directory = lib.mkIf onDarwin (
    lib.mkDefault (
      if account == null then
        throw "caisson's `darwin-parent` hjem module finds no account for the hjem user `${config.user}` in `users.users` of the nix-darwin configuration that declares it."
      else if account.home == null then
        throw "caisson's `darwin-parent` hjem module finds no home directory for the hjem user `${config.user}`: `users.users.${config.user}.home` of the nix-darwin configuration that declares it is not set."
      else
        account.home
    )
  );
}
