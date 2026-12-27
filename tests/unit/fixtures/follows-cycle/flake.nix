# SPDX-License-Identifier: MIT
#
# Two inputs whose follows paths name each other.
{
  inputs = {
    first.follows = "second";
    second.follows = "first";
  };

  outputs =
    { first, ... }:
    {
      value = first;
    };
}
