# SPDX-License-Identifier: MIT
#
# How the record and the messages of caisson write files, positions,
# paths, and code.
{
  final,
  closure-lib,
  h,
}:
let
  inherit (h)
    definitionFileOf
    definitionPositionOf
    inSource
    positionAt
    positionOf
    projectOfFile
    showNamePath
    showPath
    ;
in
{
  # A file as the record writes it: a file inside a source in the
  # Nix store relative to that source, the way a project's files are
  # named in the project, and any other file as it is. The source is
  # the first component of the path under `builtins.storeDir`,
  # whatever the depth of the store directory.
  inSource =
    file:
    let
      string = toString file;
      prefix = builtins.storeDir + "/";
      length = builtins.stringLength prefix;
      inside = builtins.match "[^/]*/(.*)" (
        builtins.substring length (builtins.stringLength string) string
      );
    in
    if builtins.substring 0 length string == prefix && inside != null then
      builtins.head inside
    else
      string;

  /**
    The project whose source contains a file, among the sources the
    library manifest records.

    It is
    [`lib.caisson.projectOfFile`](lib-caisson.md#lib.caisson.projectOfFile)
    applied to the library manifest. The project is named as a
    `declaration` event's `origin` names it. The result is null
    when no source contains the file. A composition with no manifest
    records no source.

    # Inputs

    `file`

    : The file.

    # Type

    ```
    projectOfFile :: Path | String -> Null | String
    ```
  */
  projectOfFile = final.caisson-core.projectOfFile (
    if final.caisson-core.libManifest or null == null then { } else final.caisson-core.libManifest
  );

  /**
    A position in a file, in the shape that the manifests record.

    This function and its neighbours give positions in the shape that
    the manifests record, and write positions and paths in messages.
    `positionAt file line` is a position in `file`: the project whose
    source contains the file
    ([`projectOfFile`](lib-caisson-integrations.md#lib.caisson.integrations.projectOfFile)),
    the file as the record writes it, and `line`, which may be null. A
    file inside a source in the Nix store is written relative to that
    source, the way a project's files are named in the project. Any
    other file is written as it is.

    # Inputs

    `file`

    : The file.

    `line`

    : The line number, or null.

    # Type

    ```
    positionAt ::
      Path | String
      -> Null | Int
      -> { project :: Null | String; file :: String; line :: Null | Int; }
    ```
  */
  positionAt = file: line: {
    project = projectOfFile file;
    file = inSource file;
    inherit line;
  };

  /**
    The file that contains a definition that the module system records as
    coming from a file, written as the record writes files.

    The module system records a module imported from a directory under
    the directory, and Nix imports that module from the directory's
    `default.nix`, so a directory gives that file.

    # Inputs

    `file`

    : The file that the module system records.

    # Type

    ```
    definitionFileOf :: Path | String -> String
    ```
  */
  definitionFileOf =
    file:
    let
      string = toString file;
    in
    inSource (
      if final.hasPrefix "/" string && builtins.pathExists "${string}/default.nix" then
        "${string}/default.nix"
      else
        string
    );

  /**
    The position of a definition that the module system records as
    coming from a file.

    It is the position
    ([`positionAt`](lib-caisson-integrations.md#lib.caisson.integrations.positionAt))
    of the file that contains the definition
    ([`definitionFileOf`](lib-caisson-integrations.md#lib.caisson.integrations.definitionFileOf)),
    with a null `line`.

    # Inputs

    `file`

    : The file that the module system records.

    # Type

    ```
    definitionPositionOf ::
      Path | String
      -> { project :: Null | String; file :: String; line :: Null; }
    ```
  */
  definitionPositionOf = file: positionAt file null // { file = definitionFileOf file; };

  /**
    A path of `{ type; name; }` segments as a refusal prints it.

    Each segment is written `<type> <name>`, and the segments are
    separated by ` / `, as the refusals that
    [`publish`](lib-caisson-integrations.md#lib.caisson.integrations.publish)
    raises print a path.

    # Inputs

    `path`

    : The segments.

    # Type

    ```
    showPath :: [{ type :: String; name :: String; }] -> String
    ```

    # Examples

    ```nix
    showPath [
      {
        type = "structural";
        name = "rack";
      }
      {
        type = "nixos";
        name = "nas-1";
      }
    ]
    => "structural rack / nixos nas-1"
    ```
  */
  showPath =
    path:
    builtins.concatStringsSep " / " (builtins.map (segment: "${segment.type} ${segment.name}") path);

  /**
    The position
    ([`positionAt`](lib-caisson-integrations.md#lib.caisson.integrations.positionAt))
    for what `builtins.unsafeGetAttrPos` returns, and null for null.

    # Inputs

    `position`

    : What `builtins.unsafeGetAttrPos` returns.

    # Type

    ```
    positionOf ::
      Null | { file :: String; line :: Int; ... }
      -> Null | { project :: Null | String; file :: String; line :: Int; }
    ```
  */
  positionOf = position: if position == null then null else positionAt position.file position.line;

  /**
    The positions where an entry of an option whose value is an
    attribute set is defined.

    `definitionCodeOf option name` gives, for each definition of
    `option` that defines the entry `name`, the position where the
    definition writes the name: the project, the file, and the line
    number. A definition that has no position for the name,
    because a function built the attribute set, has the file that the
    module system records for it and a null `line`
    ([`definitionPositionOf`](lib-caisson-integrations.md#lib.caisson.integrations.definitionPositionOf)).

    # Inputs

    `option`

    : An option of a configuration.

    `name`

    : The entry.

    # Type

    ```
    definitionCodeOf ::
      AttrSet
      -> String
      -> [{ project :: Null | String; file :: String; line :: Null | Int; }]
    ```
  */
  definitionCodeOf =
    option: name:
    builtins.concatMap (
      definition:
      if builtins.isAttrs definition.value && definition.value ? ${name} then
        let
          position = builtins.unsafeGetAttrPos name definition.value;
        in
        [
          (if position == null then definitionPositionOf definition.file else positionOf position)
        ]
      else
        [ ]
    ) option.definitionsWithLocations;

  /**
    Positions as a message writes them.

    Each position is written `<project>: <file>:<line>`, and the
    positions are separated by commas. It leaves out the project where
    it is null, and the line number where it is null.

    # Inputs

    `code`

    : The positions, as
      [`definitionCodeOf`](lib-caisson-integrations.md#lib.caisson.integrations.definitionCodeOf)
      gives them.

    # Type

    ```
    showCode ::
      [{ project :: Null | String; file :: String; line :: Null | Int; }]
      -> String
    ```

    # Examples

    ```nix
    showCode [
      {
        project = "caisson";
        file = "modules/nixos/default/default.nix";
        line = 12;
      }
      {
        project = null;
        file = "configs/nixos/laptop";
        line = null;
      }
    ]
    => "caisson: modules/nixos/default/default.nix:12, configs/nixos/laptop"
    ```
  */
  showCode =
    code:
    builtins.concatStringsSep ", " (
      builtins.map (
        position:
        (if (position.project or null) == null then "" else "${position.project}: ")
        + (if position.line == null then position.file else "${position.file}:${toString position.line}")
      ) code
    );

  /**
    A path by the attribute names of configurations, written as an
    address under the manifests' `children`. Each name that is not an
    identifier is quoted, as `lib.strings.escapeNixIdentifier` quotes
    it.

    The empty path is written as "the top configuration", so a caller passes
    a path from the top configuration, such as
    [`lib.caisson.namePathOf`](lib-caisson.md#lib.caisson.namePathOf)
    gives and
    [`checkNodesOf`](lib-caisson-integrations.md#lib.caisson.integrations.checkNodesOf)
    returns.

    # Inputs

    `namePath`

    : The segments, from the top configuration.

    # Type

    ```
    showNamePath :: [{ type :: String; name :: String; }] -> String
    ```

    # Examples

    ```nix
    showNamePath [
      {
        type = "structural";
        name = "rack";
      }
      {
        type = "nixos";
        name = "nas-1";
      }
    ]
    => "children.structural.rack.children.nixos.nas-1"
    showNamePath [
      {
        type = "structural";
        name = "web.example";
      }
    ]
    => "children.structural.\"web.example\""
    showNamePath [ ]
    => "the top configuration"
    ```
  */
  showNamePath =
    namePath:
    if namePath == [ ] then
      "the top configuration"
    else
      builtins.concatStringsSep "." (
        builtins.map (
          segment:
          "children.${final.strings.escapeNixIdentifier segment.type}.${final.strings.escapeNixIdentifier segment.name}"
        ) namePath
      );

  /**
    The file that caisson gives a configuration's inline module,
    so that error messages can say where its definitions came from.

    An inline module is a `configModule` given as a function, or as an
    attribute set with no `_file` and no `key`
    ([`configModuleOf`](lib-caisson-integrations.md#lib.caisson.integrations.configModuleOf)).
    The module system labels that module's definitions with this
    file, and so do the refusals that caisson raises.

    # Inputs

    `manifest`

    : The configuration's manifest.

    # Type

    ```
    inlineModuleFile :: Manifest -> String
    ```

    # Examples

    For the NixOS configuration `laptop` nested in a top configuration
    evaluated for `x86_64-linux`, the result is "the inline module of
    the nixos configuration `laptop`, at
    children.system.x86_64-linux.children.nixos.laptop".
  */
  inlineModuleFile =
    manifest:
    let
      named = if manifest ? name then " `${toString manifest.name}`" else "";
      namePath = final.caisson-core.namePathOf manifest;
    in
    if namePath == [ ] then
      "the inline module of the ${manifest.type} top configuration${named}"
    else
      "the inline module of the ${manifest.type} configuration${named}, at ${showNamePath namePath}";

  /**
    A file as a caisson message shows it.

    A path is shown in backticks. An inline module file
    ([`inlineModuleFile`](lib-caisson-integrations.md#lib.caisson.integrations.inlineModuleFile))
    is shown as it reads, since it contains backticks.

    # Inputs

    `file`

    : The file of a definition.

    # Type

    ```
    showDefinitionFile :: Path | String -> String
    ```
  */
  showDefinitionFile =
    file:
    let
      string = toString file;
    in
    if final.hasPrefix "the inline module of " string then string else "`${string}`";

  /**
    A published name, from the segments that
    [`lib.caisson.elide`](lib-caisson.md#lib.caisson.elide) keeps of a
    path: the segments in path order, separated by `/`. Every name
    that caisson publishes is written with it.

    # Inputs

    `segments`

    : The segments that `elide` keeps.

    # Type

    ```
    displayName :: [String] -> String
    ```

    # Examples

    ```nix
    displayName [
      "laptop"
      "installer"
    ]
    => "laptop/installer"
    ```
  */
  displayName = builtins.concatStringsSep "/";

  # The path of an entry as a refusal prints it: with the systems
  # on it, which its name leaves out.
  showEntryPath = entry: showPath (entry.pathWithSystems or entry.path);
}
