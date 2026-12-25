# SPDX-License-Identifier: MIT
#
# The NixOS configuration `plain` with the closure layer, which the
# caisson top that declares it evaluates.
{ ... }:
{ config, lib, ... }:
{
  boot.loader.grub.enable = false;
  fileSystems."/" = {
    device = "none";
    fsType = "tmpfs";
  };
  system.stateVersion = "25.05";
}
