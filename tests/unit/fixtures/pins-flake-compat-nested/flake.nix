# SPDX-License-Identifier: MIT
# pins.flake-compat test fixture: a relative path input that is a flake
# and declares a relative path input inside its tree, and an input that
# follows that inner input. Both are read without fetching.
{
  inputs = {
    outer.url = "path:./outer";
    inner.follows = "outer/inner";
  };
  outputs = _: { };
}
