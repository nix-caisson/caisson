# SPDX-License-Identifier: MIT
#
# An input whose follows path names an input of an input that the
# input does not have.
{
  inputs = {
    dependency.url = "path:./dependency";
    nested.follows = "dependency/absent";
  };

  outputs =
    { nested, ... }:
    {
      value = nested;
    };
}
