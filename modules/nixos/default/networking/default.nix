# SPDX-License-Identifier: MIT
#
# The host name of a NixOS configuration defaults to its attribute name
# in the parent's `caisson.nixos.configurations`. So the NixOS
# configuration `caisson.nixos.configurations.nas-1` names the computer
# it runs on `nas-1`. A NixOS host name has no dots, so a name with
# dots is split at its first dot: the NixOS configuration
# `caisson.nixos.configurations."db.example.org"` has the host name
# `db` and the domain `example.org`. Both defaults are at
# `mkDefault` priority, so a definition of `networking.hostName` or
# `networking.domain` in a module of the NixOS configuration replaces
# it. A NixOS configuration
# with no name, a caisson top of a composition that declares none on mkLib,
# keeps NixOS's default. A NixOS configuration evaluated without
# NixOS's networking module, such as by the minimal NixOS evaluator,
# has no host name to set.
{ ... }:
{ lib, options, ... }:
let
  name = lib.caisson-core.evalManifest.name or null;
  labels = lib.splitString "." name;
in
{
  config = lib.optionalAttrs (name != null && options ? networking.hostName) {
    networking = {
      hostName = lib.mkDefault (builtins.head labels);
    }
    // lib.optionalAttrs (builtins.length labels > 1) {
      domain = lib.mkDefault (lib.concatStringsSep "." (builtins.tail labels));
    };
  };
}
