# SPDX-License-Identifier: MIT
#
# The aspect `gaming`: a NixOS part that a test reads back, and the
# home-manager part registered as `gaming` in the class homeManager.
{ closure-lib, ... }:
closure-lib.caisson.denish.mkAspect {
  nixos =
    { ... }:
    {
      systemd.services.gaming = "from the NixOS part";
    };
  homeManager = closure-lib.caisson.modules.homeManager.gaming;
}
