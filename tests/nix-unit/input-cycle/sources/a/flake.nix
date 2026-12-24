# SPDX-License-Identifier: MIT
#
# A flake of the input cycle of the nix-unit test: its input `b` is
# the flake that has this flake as its input `a`.
{
  outputs =
    { b, ... }:
    {
      name = "a";
      inputName = b.name;
    };
}
