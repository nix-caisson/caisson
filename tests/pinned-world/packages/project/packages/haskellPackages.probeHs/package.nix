# A Haskell package written as nixpkgs writes them, in the subscope of
# `haskellPackages`, a set with `extend` and no `overrideScope`.
{ ... }:
{
  mkDerivation,
  base,
  zlib,
  lib,
}:
mkDerivation {
  pname = "probe-hs";
  version = "0.1";
  src = ../../../haskell-probe;
  isLibrary = false;
  isExecutable = true;
  executableHaskellDepends = [
    base
    zlib
  ];
  license = lib.licenses.mit;
  mainProgram = "probe-hs";
}
