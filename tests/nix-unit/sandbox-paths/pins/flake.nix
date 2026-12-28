# SPDX-License-Identifier: MIT
# The pins of the `sandbox-paths` library read with pins.flake-compat:
# a relative path input that is not a flake, read without fetching.
{
  inputs.data = {
    url = "path:./data";
    flake = false;
  };
  outputs = _: { };
}
