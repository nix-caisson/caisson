# SPDX-License-Identifier: MIT
#
# A hjem module for a hjem configuration nested in a NixOS or
# system-manager configuration. It sets the home directory of the user
# from the account the NixOS or system-manager configuration declares,
# as hjem's NixOS module does for the users it embeds. The module
# `hjem-activation` of that configuration refuses a user it has no
# enabled account for.
#
# caisson does not use hjem's NixOS module. A NixOS or system-manager
# configuration adds this module to the modules that the hjem
# configurations declared in it import by default, directly or through
# structural configurations; caisson's `default` module of either class
# does that, through `caisson.forDirectChildren`. The module is registered as `nixos-parent`. A
# hjem configuration that passes `moduleImports` selects its modules
# itself, and gets this module only if it lists it.
#
# The module gets the NixOS or system-manager configuration through
# the manifest of the hjem configuration, so it can only be imported by
# a hjem configuration that has a NixOS or system-manager configuration
# above it.
{ ... }:
# `lib` is the library of the hjem configuration, and `config` holds its
# evaluated options.
{ lib, config, ... }:
let
  # The evaluated options of the parent NixOS or system-manager
  # configuration of the hjem configuration. They come from the result of
  # the childless evaluation of the parent, which leaves out the
  # configurations nested in the parent.
  parent = lib.caisson.integrations.nearestOf [
    "nixos"
    "system-manager"
  ] lib.caisson.evalManifest;
  parentConfig = parent.value.config;

  # The account of the user, when that configuration declares one.
  account = (parentConfig.users.users or { }).${config.user} or null;
in
{
  # When that configuration declares no account for the user, forcing
  # `directory` fails with a message that names the user, in case it is
  # forced before the activation module refuses the hjem configuration.
  config.directory = lib.mkDefault (
    if account == null then
      throw "caisson's `nixos-parent` hjem module finds no account for the hjem user `${config.user}` in `users.users` of the ${
        { nixos = "NixOS"; }.${parent.type} or parent.type
      } configuration that declares it."
    else
      account.home
  );
}
