# SPDX-License-Identifier: MIT
#
# A NixOS configuration written without the closure layer: its first
# argument requires `config` and `lib`, which the closure attrset does
# not hold.
{ config, lib, ... }:
{
  boot.loader.grub.enable = false;
  fileSystems."/" = {
    device = "none";
    fsType = "tmpfs";
  };
  system.stateVersion = "25.05";
}
