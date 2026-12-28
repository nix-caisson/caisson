# SPDX-License-Identifier: MIT
#
# The nix-unit configuration `sandbox-paths`: its cases compare the
# paths of the eval data directories and the source directories of the
# library, and the dependencies that are no flake, in the build sandbox
# with what they are outside it. The file of the cases is written here,
# with each value the library gives outside the sandbox as the value a
# case expects.
{ ... }:
{ lib, ... }:
let
  plain = value: builtins.unsafeDiscardStringContext (toString value);
  # A dependency that is no flake, without its `pin`, which fails when
  # read in the sandbox, and its `upgrade`. Each `outPath` is written
  # as `path`: `builtins.toJSON` writes a set with an `outPath` as that
  # string alone.
  nonFlake = dependency: {
    names = builtins.attrNames (
      builtins.removeAttrs dependency [
        "pin"
        "upgrade"
      ]
    );
    sourceInfo = builtins.removeAttrs dependency.sourceInfo [ "outPath" ] // {
      path = plain dependency.sourceInfo.outPath;
    };
    path = plain dependency.outPath;
  };
  outside = builtins.toJSON {
    evalDataDir = plain lib.caisson.evalDataDirs.keys.admins;
    evalDataDirString = {
      type = builtins.typeOf lib.caisson.evalDataDirs.strings.below-a-dependency;
      path = plain lib.caisson.evalDataDirs.strings.below-a-dependency;
    };
    belowACopy = plain lib.caisson.sourceDirs.below.copy;
    belowADependency = plain lib.caisson.sourceDirs.below.dependency;
    tree = nonFlake lib.caisson.dependencies.tree;
    data = nonFlake lib.caisson.dependencies.data;
  };
in
{
  tests = builtins.toFile "sandbox-paths-tests.nix" ''
    { lib, dependencies, ... }:
    let
      outside = builtins.fromJSON '''${outside}''';
      plain = value: builtins.unsafeDiscardStringContext (toString value);
      nonFlake = dependency: {
        names = builtins.attrNames (builtins.removeAttrs dependency [ "pin" "upgrade" ]);
        sourceInfo = builtins.removeAttrs dependency.sourceInfo [ "outPath" ] // {
          path = plain dependency.sourceInfo.outPath;
        };
        path = plain dependency.outPath;
      };
    in
    {
      # The eval data directory of a library with no root is at the
      # path it has outside the sandbox.
      testTheEvalDataDirIsAtItsPathOutside = {
        expr = toString lib.caisson.evalDataDirs.keys.admins;
        expected = outside.evalDataDir;
      };
      # An eval data directory registered as a string with the store
      # path of a dependency as its context is the same string, and
      # interpolating it gives that store path, not a copy.
      testAnEvalDataDirStringIsTheSameString = {
        expr = {
          type = builtins.typeOf lib.caisson.evalDataDirs.strings.below-a-dependency;
          path = plain "''${lib.caisson.evalDataDirs.strings.below-a-dependency}";
        };
        expected = outside.evalDataDirString;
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
      # A dependency that is no flake has its source information,
      # `sourceInfo` and `outPath`, as Nix gives it outside the
      # sandbox, in the library and in the dependencies of the
      # configuration.
      testANonFlakeDependencyHasItsSourceInfo = {
        expr = [
          (nonFlake lib.caisson.dependencies.tree)
          (nonFlake dependencies.tree)
        ];
        expected = [
          outside.tree
          outside.tree
        ];
      };
      # A relative path input that is no flake has the source
      # information of the tree it lies in, as outside the sandbox.
      testARelativeNonFlakeDependencyHasTheSourceInfoOfItsTree = {
        expr = [
          (nonFlake lib.caisson.dependencies.data)
          (nonFlake dependencies.data)
          (builtins.readFile (dependencies.data + "/file"))
        ];
        expected = [
          outside.data
          outside.data
          "data\n"
        ];
      };
    }
  '';
}
