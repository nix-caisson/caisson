# SPDX-License-Identifier: MIT
#
# A flake of the registered world. The top configuration of that world,
# `configs/structural/pinned-world`, declares it.
{ ... }:
{ ... }:
{
  perSystem =
    { pkgs, ... }:
    {
      packages.default = pkgs.hello;
    };
}
