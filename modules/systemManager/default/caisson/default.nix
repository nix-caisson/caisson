# SPDX-License-Identifier: MIT
#
# The `caisson.*` part of the default system-manager module.
{ closure-lib, ... }:
{ ... }:
{
  imports = [
    # `forDirectChildren.nix` sets options under
    # `caisson.forDirectChildren`. The core module declares those
    # options.
    closure-lib.caisson.modules.systemManager.core
    (import ./forDirectChildren.nix { inherit closure-lib; })
  ];
}
