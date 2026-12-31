# SPDX-License-Identifier: MIT
#
# The package config `default` of a library:
# `lib.caisson.nixpkgs.mkConfiguration { }`, the source resolved under
# the `nixpkgs` key, built for the systems of the mkLib call, with the
# default selections of the `nixpkgsConfig` class and of the package
# overlays. A library that composes no nixpkgs integration, resolves no
# `nixpkgs` source or declares no `systems` gets the empty set.
#
# `lib.caisson.conventions` gives it as its `pkgSets` where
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
