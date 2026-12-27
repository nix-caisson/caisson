# SPDX-License-Identifier: MIT
#
# An input that follows the empty path is the flake itself, and a
# follows path that starts at that input steps into the inputs of the
# flake.
{
  inputs = {
    me.follows = "";
    dependency.url = "path:./dependency";
    throughMe.follows = "me/dependency";
  };

  outputs =
    {
      self,
      me,
      throughMe,
      ...
    }:
    {
      marker = "follows-self";
      meIsTheFlake = me.marker == "follows-self" && me.outPath == self.outPath;
      throughMe = throughMe.text;
    };
}
