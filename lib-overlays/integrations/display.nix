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

  # The project whose source holds a file, as the manifest of this
  # library knows the sources (`caisson-core.projectOfFile`), named
  # as the `origin` of a `declaration` event names it, null where no
  # source holds the file. A composition with no manifest knows no
  # source.
  projectOfFile = final.caisson-core.projectOfFile (
    if final.caisson-core.libManifest or null == null then { } else final.caisson-core.libManifest
  );

  # A position in `file` as the record holds it: the project whose
  # source holds the file (`projectOfFile`), the file as the record
  # writes it (`inSource`), and the line number `line`, null where
  # there is none.
  positionAt = file: line: {
    project = projectOfFile file;
    file = inSource file;
    inherit line;
  };

  # The file that holds a definition the module system records as
  # coming from `file`, as the record writes it (`inSource`). The
  # module system records a module imported from a directory under
  # the directory, and Nix reads that module from the `default.nix`
  # of the directory, so a directory gives that file.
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

  # The position of a definition the module system records as
  # coming from `file`, as the record holds it (`positionAt`): the
  # file that holds the definition (`definitionFileOf`) and a `line`
  # of null.
  definitionPositionOf = file: positionAt file null // { file = definitionFileOf file; };

  showPath =
    path:
    builtins.concatStringsSep " / " (builtins.map (segment: "${segment.type} ${segment.name}") path);

  # What `builtins.unsafeGetAttrPos` returns as a position of the
  # record (`positionAt`): its project, its file and its line number,
  # null when it returns none.
  positionOf = position: if position == null then null else positionAt position.file position.line;

  # The positions of the definitions of the entry `name` of
  # `option`, an option of a configuration whose value is an
  # attribute set, as the record writes code: for each definition that defines
  # the entry, the project, the file and the line number where the
  # definition writes the name. A definition that carries no
  # position for the name, because a function built the attribute
  # set, has the file the module system records for it and a
  # `line` of null (`definitionPositionOf`).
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

  # Code positions as a message writes them: `<project>: <file>:<line>`,
  # without the project where it is null and without the line number
  # where it is null.
  showCode =
    code:
    builtins.concatStringsSep ", " (
      builtins.map (
        position:
        (if (position.project or null) == null then "" else "${position.project}: ")
        + (if position.line == null then position.file else "${position.file}:${toString position.line}")
      ) code
    );

  # A path by the attribute names of configurations, as an
  # address under the `children` of the manifests from where it
  # starts. The empty path is written as "the caisson top", so a
  # caller passes a path from the caisson top, such as
  # `caisson-core.namePathOf` gives and `checkNodesOf` holds.
  showNamePath =
    namePath:
    if namePath == [ ] then
      "the caisson top"
    else
      builtins.concatStringsSep "." (
        builtins.map (segment: "children.${segment.type}.${segment.name}") namePath
      );

  # The file of the inline module of the configuration of
  # `manifest`: the `configModule` it is given as a function or as
  # an attribute set with no `_file` and no `key`
  # (`configModuleOf`). The module system names the definitions of
  # that module with it, and so do the refusals of caisson
  # (classKeys.nix).
  inlineModuleFile =
    manifest:
    let
      named = if manifest ? name then " `${toString manifest.name}`" else "";
    in
    "the inline module of the ${manifest.type} configuration${named}, at ${showNamePath (final.caisson-core.namePathOf manifest)}";

  # The file of a definition as a message of caisson names it: in
  # backticks, or as it reads for the inline module of a
  # configuration (`inlineModuleFile`), which holds backticks of its
  # own.
  showDefinitionFile =
    file:
    let
      string = toString file;
    in
    if final.hasPrefix "the inline module of " string then string else "`${string}`";

  # A published name, from the segments `caisson-core.elide` keeps
  # of a path: the segments in path order, separated by `/`. Every
  # name caisson publishes is written here.
  displayName = builtins.concatStringsSep "/";

  # The path of an entry as a refusal prints it: with the systems
  # on it, which its name is read without.
  showEntryPath = entry: showPath (entry.pathWithSystems or entry.path);
}
