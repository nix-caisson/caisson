# SPDX-License-Identifier: MIT
# pins.flake test fixture: the tree of a flake with no flake.lock, as
# Nix evaluates a flake it locks in memory; only its input
# declarations are read.
{
  inputs = {
    declared.url = "github:example/declared";
    follower.follows = "declared";
    nested.follows = "declared/inner";
    self-follower.follows = "";
    attributes = {
      type = "github";
      owner = "example";
      repo = "attributes";
      flake = false;
    };
    indirect.flake = false;
  };
  outputs = _: { };
}
