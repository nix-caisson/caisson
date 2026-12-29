# The selector of `exportRecordFollowsTheSelector`, in a module that a
# configuration imports from this directory.
{ lib, ... }:
{
  caisson.exported.nixos =
    configurations:
    lib.mapAttrs' (name: lib.nameValuePair "office-${name}") (
      lib.filterAttrs (name: _: !lib.hasPrefix "lab-" name) configurations
    );
  caisson.exportNote.nixos = "office NixOS configurations take the site prefix; lab NixOS configurations stay unpublished";
}
