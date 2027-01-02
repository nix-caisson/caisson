# SPDX-License-Identifier: MIT
#
# The default module of the topology class.
#
# The nearest NixOS configurations nested in a nix-topology
# configuration are the NixOS configurations in its diagram. This module adds
# caisson's NixOS module `topology`, which imports the NixOS module of
# nix-topology from the nix-topology source of the nix-topology
# configuration, to the modules that such a NixOS configuration imports
# by default. A NixOS configuration nested in one of those NixOS
# configurations is not in the diagram and does not get it. A NixOS configuration that passes
# `moduleImports` selects its modules itself. It is drawn when it lists
# `topology`, as `caisson/topology` in a flake that lists caisson in
# `projects`, and it is left out of the diagram when it does not.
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
