# SPDX-License-Identifier: MIT
#
# A flake whose `outputs` takes `self` and `nixpkgs` and no other
# argument, and which declares no other input.
{
  outputs =
    { self, nixpkgs }:
    {
      value = nixpkgs.text;
    };
}
