# SPDX-License-Identifier: MIT
# A relative path input that declares a relative path input, which lies
# inside this flake's tree.
{
  inputs.inner = {
    url = "path:./inner";
    flake = false;
  };
  outputs =
    { inner, ... }:
    {
      innerPath = inner.outPath;
    };
}
