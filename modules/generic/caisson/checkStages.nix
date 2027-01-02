# SPDX-License-Identifier: MIT
#
# The stages of the checks of a top configuration. A stage selects checks
# from the check record of the top configuration, and it says nothing about how to build them:
# a stage holds when every check it selects has been built.
{ lib, ... }:
let
  types = import ./types.nix { inherit lib; };
in
{
  options.caisson.checkStages = lib.mkOption {
    type = lib.types.attrsOf types.checkStage;
    default = { };
    example = lib.literalExpression ''
      {
        pull-request = {
          description =
            "The checks pass that a pull request builds before it merges.";
          select = entry: entry.category != "vm";
        };
      }
    '';
    description = ''
      The top configuration declares check stages with this option. A stage
      names a set of checks, and it holds when each of them has been
      built.

      The option holds the check stages this configuration declares, by
      name. A stage selects checks from the check record, and it says
      nothing about how to build them: a stage holds when every check it
      selects has been built. Stages are declared in the top configuration,
      the outermost configuration in the project. A stage declared in a
      configuration nested in the top configuration is refused, unless the
      configuration is a deferred configuration or is nested in a
      deferred configuration, which the top configuration does not evaluate.
      The derivation for each check in that configuration fails with
      the refusal, and
      so does its entry in the check record. The check names are evaluated,
      and the checks in the other configurations evaluate. A nested
      configuration that declares a stage and turns off its other
      checks still has the check `evaluation`, which fails with the
      refusal. One that also turns off `evaluation`
      (`caisson.checks.evaluation.enable = false`) has no check, and its
      stage fails nothing. The top configuration records each stage in `checkStages` in
      its manifest.
    '';
  };
}
