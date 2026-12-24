# SPDX-License-Identifier: MIT
#
# A flake of the input cycle of the nix-unit test: its input `a` is
# the flake that has this flake as its input `b`.
{
  outputs =
    { a, ... }:
    {
      name = "b";
      inputName = a.name;
    };
}
