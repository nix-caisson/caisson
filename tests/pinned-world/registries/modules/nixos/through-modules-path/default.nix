# SPDX-License-Identifier: MIT
#
# A NixOS module that imports a module of NixOS through the special
# argument `modulesPath`. Its evaluation alone throws, since the
# check `registries` passes no `modulesPath`. The check
# `registriesEvaluatesEachUnselectedEntryAlone` of the pinned-world
# suite registers it unselected and reads that the check `registries`
# passes.
{ ... }:
{ modulesPath, ... }:
{
  imports = [ (modulesPath + "/profiles/minimal.nix") ];
}
