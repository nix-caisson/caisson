# SPDX-License-Identifier: MIT
#
# The readers of a packages directory: each gives the `packages`
# registry of `mkLib`, an attribute set from the attribute path of each
# package to its package.nix, for a directory laid out by attribute
# path. A directory name is the attribute path written in Nix syntax,
# so a segment that holds a dot is quoted (`nodePackages."foo.js"`),
# and `mkPackages` of caisson-core reads the quotes.
#
# Neither reader probes for files. Each lists the directories at a
# fixed depth and builds the path of the package.nix in each, so a
# directory without one fails where its package is called. A file at
# that depth is not a package and is not listed. A directory that does
# not exist registers nothing.
#
# It uses builtins only, so `conventions` reads it before any library
# exists.
let

  # The names of the directories in `dir`, a symlink to one included;
  # none where `dir` does not exist.
  directoriesIn =
    dir:
    if !builtins.pathExists dir then
      [ ]
    else
      let
        entries = builtins.readDir dir;
      in
      builtins.filter (name: entries.${name} == "directory" || entries.${name} == "symlink") (
        builtins.attrNames entries
      );

  # `dir/<name>/package.nix` for each directory `name` in `dir`, by name.
  packagesIn =
    dir:
    builtins.listToAttrs (
      builtins.map (name: {
        inherit name;
        value = dir + "/${name}/package.nix";
      }) (directoriesIn dir)
    );

  /**
    The `packages` registry of a directory that holds one directory per
    package, named after the package's attribute path:
    `dir/<attr.path>/package.nix`. A segment that holds a dot is written
    in double quotes, as in Nix.

    # Inputs

    `dir`

    : The packages directory, such as `./packages`.

    # Type

    ```
    packagesFromDirectory :: Path -> { ${attrPath} :: Path }
    ```

    # Examples

    ```nix
    # packages/topside/package.nix
    # packages/kdePackages.qtTopside/package.nix
    packagesFromDirectory ./packages
    => {
      "kdePackages.qtTopside" = ./packages/kdePackages.qtTopside/package.nix;
      topside = ./packages/topside/package.nix;
    }
    ```
  */
  packagesFromDirectory = dir: packagesIn dir;

  /**
    The `packages` registry of a directory sharded as nixpkgs' by-name
    is: `dir/<shard>/<attr.path>/package.nix`. The shard is the first
    two characters of the last segment of the attribute path,
    lowercased, as in `qt/kdePackages.qtTopside`. The reader does not
    check the shard: a package under the wrong shard is read under its
    directory name all the same.

    # Inputs

    `dir`

    : The sharded packages directory, such as `./packages`.

    # Type

    ```
    packagesFromShardedDirectory :: Path -> { ${attrPath} :: Path }
    ```

    # Examples

    ```nix
    # packages/to/topside/package.nix
    # packages/qt/kdePackages.qtTopside/package.nix
    packagesFromShardedDirectory ./packages
    => {
      "kdePackages.qtTopside" = ./packages/qt/kdePackages.qtTopside/package.nix;
      topside = ./packages/to/topside/package.nix;
    }
    ```
  */
  packagesFromShardedDirectory =
    dir:
    builtins.foldl' (registry: shard: registry // packagesIn (dir + "/${shard}")) { } (
      directoriesIn dir
    );

in
{
  inherit packagesFromDirectory packagesFromShardedDirectory;
}
