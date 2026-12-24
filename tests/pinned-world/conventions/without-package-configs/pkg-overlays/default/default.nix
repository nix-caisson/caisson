# SPDX-License-Identifier: MIT
#
# This root holds pkg-overlays alone, so it registers no configuration
# under configs/nixpkgs.
{ ... }:
{
  overlay = _final: _prev: { pinnedWorldProbe = "the set of the implied config"; };
}
