# SPDX-License-Identifier: MIT
#
# A kubenix configuration of the registered world. It imports kubenix's
# `k8s` module, which gives it the resources file its default check
# builds.
{ ... }:
{ kubenix, ... }:
{
  imports = [ kubenix.modules.k8s ];
}
