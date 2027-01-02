# SPDX-License-Identifier: MIT
#
# The default module of the `caisson-colmena` class.
#
# The nearest NixOS configurations nested in a caisson-colmena
# configuration are its nodes, and colmena takes the `deployment`
# options back from each of them. This module adds caisson's NixOS
# module `colmena-deployment`, which declares those options, to the
# modules that such a NixOS configuration imports by default. The NixOS
# configurations nested in a structural group or a disk layout that the
# caisson-colmena configuration declares get it too. A NixOS configuration nested
# in a node is not a node and does not get it.
#
# A NixOS configuration that passes `moduleImports` selects its modules
# itself, and then it lists `colmena-deployment` itself, as
# `caisson/colmena-deployment` in a flake that lists caisson in
# `projects`.
#
# `closure-lib` is the library of caisson, where `colmena-deployment`
# is registered under that name.
{ closure-lib, ... }:
{ ... }:
{
  # The option under `caisson.forNearestChildren` is declared by the
  # core module of the class.
  imports = [ closure-lib.caisson.modules.caisson-colmena.core ];

  caisson.forNearestChildren.extraDefaultModuleImports.nixos = _lib: [
    closure-lib.caisson.modules.nixos.colmena-deployment
  ];
}
