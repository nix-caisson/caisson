# SPDX-License-Identifier: MIT
#
# The structural top configuration of caisson, registered as
# configs/structural/caisson. It imports the registry selectors of
# caisson, which exports.nix holds for both top configurations.
{ ... }:
{ ... }:
{
  imports = [ ./exports.nix ];
}
