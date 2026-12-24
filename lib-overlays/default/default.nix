# SPDX-License-Identifier: MIT
#
# The lib overlays of caisson that a composition listing caisson in
# `projects` composes unless its `libOverlayImports` replaces the
# default: this entry, `caisson/default`. It defines nothing and
# imports, by registry name, the tooling, the helpers under
# `lib.caisson` that need a package set at use time and that no
# integration calls.
{ ... }:

{

  imports = [
    "tooling"
  ];

  overlay = _final: _prev: { };

}
