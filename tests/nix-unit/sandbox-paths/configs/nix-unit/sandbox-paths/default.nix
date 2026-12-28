# SPDX-License-Identifier: MIT
#
# The nix-unit configuration `sandbox-paths`: its cases compare the
# paths of the eval data directory and the source directories of the
# library in the build sandbox with the paths they have outside it. The
# file of the cases is written here, with each path the library gives
# outside the sandbox as the value a case expects.
{ ... }:
{ lib, ... }:
let
  outside = builtins.toJSON {
    evalDataDir = builtins.unsafeDiscardStringContext (toString lib.caisson.evalDataDirs.keys.admins);
    belowACopy = builtins.unsafeDiscardStringContext (toString lib.caisson.sourceDirs.below.copy);
    belowADependency = builtins.unsafeDiscardStringContext (
      toString lib.caisson.sourceDirs.below.dependency
    );
  };
in
{
  tests = builtins.toFile "sandbox-paths-tests.nix" ''
    { lib, ... }:
    let
      outside = builtins.fromJSON '''${outside}''';
    in
    {
      # The eval data directory of a library with no root is at the
      # path it has outside the sandbox.
      testTheEvalDataDirIsAtItsPathOutside = {
        expr = toString lib.caisson.evalDataDirs.keys.admins;
        expected = outside.evalDataDir;
      };
      # A source directory below the copy of a directory is at the path
      # it has outside the sandbox, and holds the files of that
      # directory.
      testASourceDirBelowACopyIsAtItsPathOutside = {
        expr = {
          path = toString lib.caisson.sourceDirs.below.copy;
          main = builtins.readFile (lib.caisson.sourceDirs.below.copy + "/main.rs");
        };
        expected = {
          path = outside.belowACopy;
          main = "fn main() {}\n";
        };
      };
      # A source directory below the store path of a dependency is at
      # the path it has outside the sandbox.
      testASourceDirBelowADependencyIsAtItsPathOutside = {
        expr = {
          path = toString lib.caisson.sourceDirs.below.dependency;
          exists = builtins.pathExists (lib.caisson.sourceDirs.below.dependency + "/flake.nix");
        };
        expected = {
          path = outside.belowADependency;
          exists = true;
        };
      };
    }
  '';
}
