# SPDX-License-Identifier: MIT
#
# The checks a configuration declares at the top level of its
# options, in a class whose evaluation result has a system: a NixOS
# configuration, a home-manager configuration. Such a configuration
# has an evaluation result for each system it is evaluated for, and
# each evaluation result declares its checks with the `pkgs` of its
# system in scope. The integration records them in the `checks` of the
# manifest, beside the default checks of the integration, and the
# top configuration gathers them under `checks.<system>` of its outputs,
# unless the configuration is a deferred configuration or is nested in
# a deferred configuration.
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
      With this option, a configuration declares its checks, or changes
      its integration's default checks. The top configuration gathers them
      into its `checks` output. It gathers none from a package config,
      a deferred configuration, or a configuration nested in a deferred
      configuration (see
      [Deferred configurations](lib.md#deferred-configurations)). See
      [Checks](../guides/checks-and-topside.md#checks).

      The option holds the checks of this evaluation result, by name,
      for its system. The option exists in every class other than the
      structural class, the flake class, and the package config class
      `nixpkgsConfig`, such as in a NixOS or home-manager
      configuration. A structural or flake-parts configuration declares
      its checks under `perSystem`. An entry with a `derivation`
      declares a check, and it names its `category`. An entry without a
      `derivation` changes the default check that the integration
      declares under the same name. It can turn the check off with
      `enable = false`, give it another `description`, or put it in
      another `category`. A `description` is a clause that completes
      "which checks this:", such as
      `the system closure of the NixOS configuration builds`. It begins
      in lowercase and has no final period. An entry with a `top` holds
      a test top configuration: a flake that `lib.caisson.callConsumerFlake`
      evaluates, or any value with a `checks` output. Each of its checks
      for this system is a check here, named `<name>-<check>` after the
      entry.

      The evaluators of terranix and nixidy return the configuration and
      not its options, so caisson passes the options through the
      configuration to get them (see
      [`caisson.terranix`](lib.md#caissonterranix-module-class-terranix)
      and [`caisson.nixidy`](lib.md#caissonnixidy-module-class-nixidy)).
      `caisson.checks.json.enable = false;` in a terranix configuration
      turns off its default `json` check.

      The top configuration gathers each check under `checks.<system>` in its
      outputs. When no other gathered check has the same name, for any
      system, the check keeps its name. Otherwise its name is prefixed
      with the names of the configurations where the checks' paths fork,
      separated by `/`. The `toplevel` checks of the NixOS
      configurations `nas-1` and `nas-2` are gathered as
      `nas-1/toplevel` and `nas-2/toplevel`. When a configuration and a
      configuration nested in it both have a check, their paths fork
      beneath the outer configuration. The outer configuration's check
      has a path that ends there, so that check keeps its name. The
      `toplevel` check of a NixOS configuration `laptop` is gathered as
      `toplevel`, and the `toplevel` check of the NixOS configuration
      `installer` nested in `laptop` as `installer/toplevel`.
      [`elide`](lib-caisson.md#lib.caisson.elide) states the rule. The
      name is the same under every system. Checks that would still share
      a name are refused, and the refusal prints each path with its
      systems.
    '';
  };
}
