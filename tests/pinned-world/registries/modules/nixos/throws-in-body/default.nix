# SPDX-License-Identifier: MIT
#
# A NixOS module whose body throws whatever its arguments. Its file
# imports, and its evaluation alone throws. The check
# `registriesRefusesAnEntryWhoseFileThrows` of the pinned-world suite
# registers it unselected and reads that the check `registries` does
# not name it.
{ ... }:
{ ... }:
throw "a registry entry whose body throws"
