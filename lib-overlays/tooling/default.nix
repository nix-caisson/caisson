# SPDX-License-Identifier: MIT
#
# The pkgs-dependent tooling: helpers that need a package set at use
# time. The composition machinery lives in caisson-core (the
# caisson-core input) and reaches composed libraries as the
# `caisson-core` namespace mkLib composes in.
{ mkLibOverlay, ... }:

{

  # The library of nixpkgs, which this overlay calls through the
  # composed library, imported by key so it is composed wherever
  # this is.
  imports = [ ((mkLibOverlay ../nixpkgs-lib) // { key = "nixpkgs-lib"; }) ];

  overlay = final: prev: {

    caisson = (prev.caisson or { }) // {

      eval-weight = ((prev.caisson or { }).eval-weight or { }) // import ./eval-weight { lib = final; };

      mkMemoizedDerivationRead = import ./mk-memoized-derivation-read.nix { lib = final; };

      mkVolatileCheck = import ./mk-volatile-check.nix;

    };

  };

}
