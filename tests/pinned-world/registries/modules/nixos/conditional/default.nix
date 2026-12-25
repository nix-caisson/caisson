# SPDX-License-Identifier: MIT
#
# A NixOS module that defines an option under `caisson` behind a
# condition on an option of NixOS, and imports nothing. No
# configuration of the pinned-world suite selects it. The check
# `registriesRefusesAnUnselectedEntryWithoutItsDeclaration` of the
# suite reads that the check `registries` evaluates it alone, without
# NixOS, and fails, because a NixOS configuration evaluated outside
# caisson has no module that declares `caisson.structural.exportNote`.
{ ... }:
{ config, lib, ... }:
{
  config = lib.mkIf config.services.openssh.enable {
    caisson.structural.exportNote = "a note of the conditional module";
  };
}
