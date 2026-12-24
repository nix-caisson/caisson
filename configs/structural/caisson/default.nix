# SPDX-License-Identifier: MIT
#
# The structural caisson top of caisson, registered as
# configs/structural/caisson. It declares the shared configuration of
# what caisson exports as `caisson.structural.configurations.impl`,
# registered in configs/structural/impl. What `impl` exports is passed
# up into the exports of this caisson top.
{ ... }:
{ lib, ... }:
{
  caisson.structural.configurations.impl = lib.caisson.structural.mkConfiguration { };
}
