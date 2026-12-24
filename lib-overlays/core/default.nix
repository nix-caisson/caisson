# SPDX-License-Identifier: MIT
#
# The lib overlays of caisson that every composition listing caisson in
# `projects` composes, whatever its `libOverlayImports` returns: this
# entry, `caisson/core`, is forced. It defines nothing and imports, by
# registry name, the framework names under `lib.caisson`, the library
# of nixpkgs and the integrations, so a namespace of caisson has the
# same names in the lib of every configuration.
{ ... }:

{

  imports = [
    "caisson-colmena"
    "caisson-disko"
    "caisson-facter"
    "caisson-microvm"
    "caisson-nixops4-composite"
    "caisson-nixops4-resource"
    "colmena"
    "disko"
    "flake-parts"
    "framework"
    "hjem"
    "home-manager"
    "home-manager-minimal"
    "integrations"
    "kubenix"
    "microvm"
    "nemacs"
    "nix-darwin"
    "nix-topology"
    "nix-unit"
    "nixidy"
    "nixops4"
    "nixos"
    "nixos-minimal"
    "nixos-test"
    "nixpkgs"
    "nixpkgs-lib"
    "nixvim"
    "nvf"
    "structural"
    "system-manager"
    "terranix"
    "treefmt-nix"
  ];

  overlay = _final: _prev: { };

}
