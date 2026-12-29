# SPDX-License-Identifier: MIT
#
# The checks a configuration declares at the top level of its
# options, in a class whose evaluation result has a system: a NixOS
# configuration, a home-manager configuration. Such a configuration
# has an evaluation result for each system it is evaluated for, and
# each evaluation result declares its checks with the `pkgs` of its
# system in scope. The integration records them in the `checks` of the
# manifest, beside the default checks of the integration, and the
# caisson top gathers them under `checks.<system>` of its outputs.
#
# The structural and flake classes do not import this module: their
# evaluation result has no single system, and they declare checks
# under `perSystem`, which is evaluated once for each system.
{ ... }:
{ lib, ... }:
let
  types = import ../caisson/types.nix { inherit lib; };
in
{
  options.caisson.checks = lib.mkOption {
    type = lib.types.attrsOf types.check;
    default = { };
    example = lib.literalExpression ''
      {
        toplevel.enable = false;
        debug-disabled = {
          derivation = pkgs.runCommand "debug-disabled" { } "touch $out";
          category = "eval";
          description = "the debug output is not published";
        };
      }
    '';
    description = ''
      The checks of this evaluation result, by name, for its system. An
      entry with a `derivation` declares a check, and it names its
      `category`. An entry without a `derivation` annotates the default
      check of the same name that the configuration's integration
      declares: it can turn the check off with `enable = false`, give it
      another `description`, or put it in another `category`. A
      `description` is a clause that completes "which checks this:", as
      in the example. It begins in lowercase and has no final period. A
      check is gathered under `checks.<system>` of the caisson top's
      outputs, under its name where no other check gathered for any
      system has that name, and otherwise under the names of the
      configurations at which the paths of those checks fork and its
      name, separated by `/`, as configurations are named in an output
      keyed by system: the check `toplevel` of the NixOS configurations
      `nas-1` and `nas-2` is `nas-1/toplevel` and `nas-2/toplevel`. A
      check whose path ends where the paths fork keeps its name: the
      check `toplevel` of the NixOS configuration `laptop` is
      `toplevel`, and that of the NixOS configuration `installer`
      nested in it is `installer/toplevel`. The name is the same under
      every system.
    '';
  };
}
