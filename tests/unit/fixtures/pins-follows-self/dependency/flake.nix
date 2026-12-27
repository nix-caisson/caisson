# SPDX-License-Identifier: MIT
# A relative path input whose input `back` follows the flake that holds
# it.
{
  inputs.back.url = "path:..";
  outputs =
    { back, ... }:
    {
      text = "dependency";
      backMarker = back.marker;
    };
}
