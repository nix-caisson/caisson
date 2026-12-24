# SPDX-License-Identifier: MIT
#
# The unit tests of the nix-unit configuration that misspells an option
# in tests/pinned-world.
{ ... }:
{
  testTrue = {
    expr = true;
    expected = true;
  };
}
