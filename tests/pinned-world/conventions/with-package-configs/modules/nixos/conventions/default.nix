# SPDX-License-Identifier: MIT
#
# A NixOS module registered from modules/nixos/conventions by
# `conventions`. The probes read its registry entry and never evaluate it.
{ ... }:
{ ... }:
{
  environment.etc."pinned-world/conventions".text = "registered by conventions";
}
