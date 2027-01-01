# SPDX-License-Identifier: MIT
#
# A NixOS module that defines an option under `caisson` and imports
# nothing. The check `registries` of a top configuration whose NixOS
# configuration selects this module fails, because a NixOS
# configuration evaluated outside caisson has no module that declares
# `caisson.exportNote.structural`. The check `registriesRefusesAnEntryWithoutItsDeclaration`
# of the pinned-world suite reads that failure.
{ ... }:
{ ... }:
{
  caisson.exportNote.structural = "a note of the undeclared module";
}
