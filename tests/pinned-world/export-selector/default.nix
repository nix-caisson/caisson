# The selector of `exportRecordFollowsTheSelector`, in a module that a
# configuration imports from this directory.
{ lib, ... }:
{
  caisson.nixos.exported =
    configurations:
    lib.mapAttrs' (name: lib.nameValuePair "office-${name}") (
      lib.filterAttrs (name: _: !lib.hasPrefix "lab-" name) configurations
    );
  caisson.nixos.exportNote = "office NixOS configurations take the site prefix; lab NixOS configurations stay unpublished";
}
