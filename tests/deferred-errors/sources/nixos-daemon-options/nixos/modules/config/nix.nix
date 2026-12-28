# A file of a stub NixOS source whose nix.nix declares the daemon
# options, as the nix.nix of nixos-unstable does. The system-manager
# integration reads its text alone.
{ lib, ... }:
{
  options = {
    nix = {
      enable = lib.mkOption {
        type = lib.types.bool;
        default = true;
      };
    };
  };
}
