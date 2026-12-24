# SPDX-License-Identifier: MIT
#
# The aspect `gaming`: a NixOS part, and the home-manager part
# registered as `gaming` in the class homeManager.
{ closure-lib, ... }:
closure-lib.caisson.denish.mkAspect {
  nixos =
    { ... }:
    {
      environment.etc.gaming.text = "from the NixOS part";
    };
  homeManager = closure-lib.caisson.modules.homeManager.gaming;
}
