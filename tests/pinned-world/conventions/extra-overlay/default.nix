# SPDX-License-Identifier: MIT
#
# A lib overlay that `conventionsExtendThroughTheRootPath` registers by
# hand beside the lib overlays read under the root's path.
{ ... }:
{
  overlay = _final: _prev: { fromExtraOverlay = true; };
}
