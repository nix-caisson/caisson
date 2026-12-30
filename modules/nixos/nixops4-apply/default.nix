# SPDX-License-Identifier: MIT
#
# A NixOS module for a NixOS configuration that NixOps4 deploys. It
# imports the `apply` NixOS module of nixops4-nixos, which adds
# `bin/apply` to the toplevel: the script that sets the system profile
# and switches to the configuration. NixOps4 runs `bin/apply switch` on
# the machine after it copies the toplevel there. Where nixpkgs declares
# `system.apply` itself, the module of nixops4-nixos adds nothing.
#
# The default module of the caisson-nixops4-resource class adds this
# module to the nearest NixOS configurations nested in a resource,
# the configurations the resource deploys.
#
# The nixops4-nixos source is the source the composition declares or pins
# under the name `nixops4-nixos`, read from the library of the
# evaluation.
{ ... }:
{ lib, ... }:
let
  found = lib.caisson-core.ecosystemSrc "nixops4-nixos";

  ecosystem = {
    name = "nixops4-nixos";
    context = "caisson's `nixops4-apply` NixOS module";
    # No argument of a configuration selects the source this module
    # resolves.
    argument = null;
    holds = [ ];
    publishes = [
      [
        "modules"
        "nixos"
        "apply"
      ]
    ];
  };

  src =
    if found == null then
      throw ''
        caisson's `nixops4-apply` NixOS module needs the nixops4-nixos source.
        Return a `nixops4-nixos` from the `defaultEcosystemSrc` function of the
        mkLib call, or pin a source named `nixops4-nixos` in the `dependencies`
        passed to mkLib.
      ''
    else
      lib.caisson.integrations.resolveEcosystemSrc ecosystem { };

  # The refusal of a source of the wrong kind, which refuses this NixOS
  # configuration alone (`refusalModule`), or null.
  refusal =
    if found == null then null else lib.caisson.integrations.ecosystemSrcRefusalOf ecosystem { };
in
{
  _file = "caisson:nixops4-apply";
  imports =
    if refusal != null then
      [ (lib.caisson.integrations.refusalModule refusal) ]
    else
      [ src.modules.nixos.apply ];
}
