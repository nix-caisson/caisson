# SPDX-License-Identifier: MIT
#
# A home-manager module registered under the name of the module of
# caisson that a NixOS configuration adds to its home-manager
# configurations. No configuration selects it.
{ ... }:
{ ... }:
{
  home.file.local-nixos-parent.text = "from the local nixos-parent";
}
