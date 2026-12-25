# SPDX-License-Identifier: MIT
#
# The aspect `gaming`: the NixOS part, the system-manager part, the
# terranix part, and the home-manager part, each registered as `gaming`
# in its class.
{ closure-lib, ... }:
closure-lib.caisson.denish.mkAspect {
  nixos = closure-lib.caisson.modules.nixos.gaming;
  systemManager = closure-lib.caisson.modules.systemManager.gaming;
  terranix = closure-lib.caisson.modules.terranix.gaming;
  homeManager = closure-lib.caisson.modules.homeManager.gaming;
}
