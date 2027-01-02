# SPDX-License-Identifier: MIT
#
# The package config `default` that a library gets where it declares
# none: `lib.caisson.nixpkgs.mkConfiguration { }`. It builds the source
# resolved under the `nixpkgs` key for each system that the mkLib call
# declares, with the `nixpkgsConfig` modules and package overlays that
# are selected by default. A library that composes no nixpkgs
# integration, resolves no `nixpkgs` source, or declares no `systems`
# gets the empty set.
#
# `lib.caisson.conventions` gives it as `pkgSets` where
# configs/nixpkgs registers nothing, and `lib.caisson.mkLib` gives it as
# `pkgSets` to a call with no `conventions` that leaves `pkgSets` out.
# It takes the library that `pkgSets` receives.
lib:
let
  nixpkgs = (lib.caisson or { }).nixpkgs or null;
in
if
  nixpkgs != null
  && lib.caisson-core.ecosystemSrc "nixpkgs" != null
  && (lib.caisson-core.libManifest.systems or null) != null
then
  { default = nixpkgs.mkConfiguration { }; }
else
  { }
