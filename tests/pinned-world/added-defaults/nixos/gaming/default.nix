# SPDX-License-Identifier: MIT
#
# A NixOS module that adds the home-manager module `gaming` to the
# defaults of the child home-manager configurations of the NixOS
# configuration that imports it.
{ closure-lib, ... }:
{ ... }:
{
  caisson.forChildren.extraDefaultModuleImports.homeManager = _lib: [
    closure-lib.caisson.modules.homeManager.gaming
  ];
}
