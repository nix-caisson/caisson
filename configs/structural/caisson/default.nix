# SPDX-License-Identifier: MIT
#
# The structural caisson top of caisson, registered as
# configs/structural/caisson. It imports the registry selectors of
# caisson, which exports.nix holds for both caisson tops.
{ ... }:
{ ... }:
{
  imports = [ ./exports.nix ];
}
