# SPDX-License-Identifier: MIT
# pins.flake-compat test fixture: an input that follows the empty path,
# which is the flake itself, a follows path that steps through that
# input into the inputs of the flake, and an input of an input that
# follows the flake itself.
{
  inputs = {
    me.follows = "";
    dependency.url = "path:./dependency";
    dependency.inputs.back.follows = "";
    throughMe.follows = "me/dependency";
  };
  outputs = _: { marker = "pins-follows-self"; };
}
