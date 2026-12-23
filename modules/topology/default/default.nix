# SPDX-License-Identifier: MIT
#
# The default module of the topology class.
#
# The nearest NixOS configurations declared inside a topology
# configuration are the NixOS configurations it reads. This module adds
# caisson's NixOS module `topology`, which imports the NixOS module of
# nix-topology from the nix-topology source of the topology
# configuration, to the modules that such a NixOS configuration imports
# by default. A NixOS configuration declared inside one of them is not
# read and does not get it. A NixOS configuration that passes
# `moduleImports` selects its modules itself, and then it lists
# `topology` itself, as `caisson/topology` in a flake that lists caisson
# in `projects`.
#
# `closure-lib` is the library of caisson, where the NixOS module
# `topology` is registered under that name.
{ closure-lib, ... }:
{ ... }:
{
  # The options under `caisson` are declared by the core module of the
  # class.
  imports = [ closure-lib.caisson.modules.topology.core ];

  caisson.forNearestChildren.extraDefaultModuleImports.nixos = _lib: [
    closure-lib.caisson.modules.nixos.topology
  ];
}
