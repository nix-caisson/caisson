# SPDX-License-Identifier: MIT
# pins.flake test fixture: the tree of a flake with no flake.lock, as
# Nix evaluates a flake it locks in memory; only its input
# declarations and the formal arguments of its `outputs` are read.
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
    typed-url = {
      type = "git";
      url = "https://example.org/typed.git";
      ref = "dev";
      submodules = true;
      flake = false;
    };
    indirect.flake = false;
    relative.url = "./sub";
    relative-parent.url = "../sub";
    relative-here.url = ".";
    relative-dir.url = "./sub?dir=inner";
    relative-path.url = "path:./sub";
  };
  # `formal` is an input Nix takes from the arguments of `outputs`.
  outputs =
    {
      self,
      declared,
      formal,
      ...
    }:
    { };
}
