# SPDX-License-Identifier: MIT
{ lib, ... }:
{

  partitions.formatter = {
    extraInputs =
      (lib.caisson.pins.flake-compat lib.caisson.evalDataDirs.flake-pins.dev-dependencies).dependencies;
    module =
      { inputs, ... }:
      {
        imports = [ inputs.treefmt-nix.flakeModule ];
        # Duplicated in configs/flake-parts/checks, whose check of the
        # formatter uses the same settings: the partition and that
        # configuration are separate evaluations, so sharing the
        # settings would need more wiring than the duplication.
        perSystem.treefmt = {
          programs.nixfmt.enable = true;
        };
      };
  };

  partitionedAttrs.formatter = "formatter";

}
