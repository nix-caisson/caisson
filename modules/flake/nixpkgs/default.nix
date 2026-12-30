# SPDX-License-Identifier: MIT
#
# The package-set flake module: hands perSystem the sets of the
# package configs declared in mkLib's `pkgSets`, and exports the
# package overlay registry, the packages of the `packages` registry,
# and, when enabled, the whole set.
{ mkModule, ... }:
{ ... }:
{
  imports = [
    (mkModule ./caisson)
  ];
}
