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
# adds this module to the modules that the hjem configurations nested
# in the nix-darwin configuration import by default; caisson's `default` darwin module does
# that, through `caisson.forChildren`. A hjem configuration that passes
# `moduleImports` selects its modules itself, and gets this module only
# if it lists it.
#
# The module reads the nix-darwin configuration through the manifest of
# the hjem configuration, so it can only be imported by a hjem
# configuration that has a nix-darwin configuration above it.
{ ... }:
# `lib` is the library of the hjem configuration, and `config` holds its
# evaluated options.
{ lib, config, ... }:
let
  parentConfig = lib.caisson.evalManifest.nearest.nix-darwin.value.config;
  account = parentConfig.users.users.${config.user} or null;
in
{
  # When the nix-darwin configuration gives no home directory, reading
  # `directory` fails with a message that names the user, in case it is
  # read before the activation module refuses the hjem configuration.
  config.directory = lib.mkDefault (
    if account == null then
      throw "caisson's `darwin-parent` hjem module finds no account for the hjem user `${config.user}` in `users.users` of the nix-darwin configuration that declares it."
    else if account.home == null then
      throw "caisson's `darwin-parent` hjem module finds no home directory for the hjem user `${config.user}`: `users.users.${config.user}.home` of the nix-darwin configuration that declares it is not set."
    else
      account.home
  );
}
