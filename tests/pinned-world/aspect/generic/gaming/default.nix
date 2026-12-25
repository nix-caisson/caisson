# SPDX-License-Identifier: MIT
#
# The aspect `gaming`: the NixOS part and the home-manager part, each
# registered as `gaming` in its class.
{ closure-lib, ... }:
closure-lib.caisson.denish.mkAspect {
  nixos = closure-lib.caisson.modules.nixos.gaming;
  homeManager = closure-lib.caisson.modules.homeManager.gaming;
}
