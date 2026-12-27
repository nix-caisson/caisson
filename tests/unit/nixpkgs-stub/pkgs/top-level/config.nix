# SPDX-License-Identifier: MIT
#
# The options of a nixpkgs config that the stub instantiation reads.
{ lib, ... }:
{
  options = {
    warnings = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [ ];
    };
    assertions = lib.mkOption {
      type = lib.types.listOf lib.types.anything;
      default = [ ];
    };
  };
}
