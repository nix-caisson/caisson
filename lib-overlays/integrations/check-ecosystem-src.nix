# SPDX-License-Identifier: MIT
#
# The check of an ecosystem source: null when the source a key
# supplies holds every file and publishes every attribute that the
# integration reading the key reads from it, and otherwise the message
# that refuses it. A source that is null is the miss: the key has no
# source, and the message names the configuration and the key and
# says where a source the key takes is selected. The message for
# any other source names the configuration, the key, the
# source, and each file or attribute the source lacks, and says which
# source the key takes. The source of a key that holds files is refused
# unless it is a source tree: a path, a string that starts with `/`, or
# an attribute set whose `outPath` is one of them. The check reads no
# other source as a path, so such a source gets the message and raises
# no evaluation error.
#
# `resolveEcosystemSrc` and `ecosystemSrcRefusalOf` of the
# integrations entry apply it to every source they resolve, with the
# files and attributes the ecosystem of the integration declares. The
# nixpkgs-lib entry, which supplies the library every other entry runs
# on, applies it to the `nixpkgs-lib` source. It uses builtins only,
# so that entry can read it before a library exists.
{
  # names the caller, e.g. "caisson.nixos"
  context,
  # the ecosystem key, e.g. "nixos"
  key,
  # the configuration argument that selects the source, e.g.
  # "ecosystemSrc", or null when no argument selects it
  argument ? "ecosystemSrc",
  # the configuration the source is resolved for, e.g. "the nixos
  # configuration `host` for x86_64-linux"
  what,
  # how the source was selected, e.g. "the dependency `nixpkgs`, which
  # `ecosystemSrc` selects"
  source,
  # the files the source holds, each a path relative to its root; a
  # list of alternatives is satisfied by any one of them
  holds,
  # the attributes the source publishes, each a list of names
  publishes ? [ ],
  # the sentences that end the message, saying where a source the key
  # takes is selected; by default they name the declarations that a
  # configuration's key is resolved from, in the order they are taken:
  # `argument` when it is not null, the `defaultEcosystemSrc` function
  # of the mkLib call, and the dependency named `key`
  remedies ?
    if argument == null then
      ''
        Return such a source as `${key}` from the `defaultEcosystemSrc` function of the mkLib
        call. Where that function returns no `${key}`, pinning the source under the name `${key}`
        in the `dependencies` passed to mkLib selects it.''
    else
      ''
        Select such a source with `${argument} = dependencies: dependencies.<name>;` on the
        configuration. Where the configuration sets no `${argument}`, returning the source as
        `${key}` from the `defaultEcosystemSrc` function of the mkLib call also selects it.
        Where that function returns no `${key}`, pinning the source under the name `${key}` in
        the `dependencies` passed to mkLib selects it.'',
}:
src:
let
  path = if builtins.isAttrs src then src.outPath or null else src;
  usable = builtins.isPath path || (builtins.isString path && builtins.substring 0 1 path == "/");
  # A key whose source holds no files reads only attributes of it, so
  # its source need not be a source tree.
  notATree = holds != [ ] && !usable;
  location =
    if path == null then
      ""
    else if builtins.isPath path || builtins.isString path then
      " (`${builtins.toString path}`)"
    else
      " (${if builtins.isInt path then "an" else "a"} ${builtins.typeOf path})";

  isHeld =
    file:
    usable
    && (
      if builtins.isPath path then
        builtins.pathExists (path + "/${file}")
      else
        builtins.pathExists "${builtins.toString path}/${file}"
    );
  showAlternatives = files: builtins.concatStringsSep " or " (builtins.map (file: "`${file}`") files);
  showHeld = entry: if builtins.isList entry then showAlternatives entry else "`${entry}`";
  entryHeld = entry: if builtins.isList entry then builtins.any isHeld entry else isHeld entry;

  isPublished =
    names:
    (builtins.foldl'
      (
        found: name:
        if found.ok && builtins.isAttrs found.value && found.value ? ${name} then
          {
            ok = true;
            value = found.value.${name};
          }
        else
          {
            ok = false;
            value = null;
          }
      )
      {
        ok = true;
        value = src;
      }
      names
    ).ok;
  showPublished = names: "`${builtins.concatStringsSep "." names}`";

  missingFiles = builtins.filter (entry: !entryHeld entry) holds;
  missingAttributes = builtins.filter (names: !isPublished names) publishes;

  joined =
    items:
    let
      n = builtins.length items;
    in
    if n == 1 then
      builtins.head items
    else if n == 2 then
      "${builtins.head items} and ${builtins.elemAt items 1}"
    else
      builtins.concatStringsSep ", " (builtins.genList (i: builtins.elemAt items i) (n - 1))
      + ", and ${builtins.elemAt items (n - 1)}";

  lacks = builtins.concatLists [
    (if notATree then [ "is not a source tree" ] else [ ])
    (
      if missingFiles == [ ] then
        [ ]
      else
        [ "does not hold ${joined (builtins.map showHeld missingFiles)}" ]
    )
    (
      if missingAttributes == [ ] then
        [ ]
      else
        [ "does not publish ${joined (builtins.map showPublished missingAttributes)}" ]
    )
  ];

  sourceForms =
    if notATree then
      "A source that holds files is a path, a string that starts with `/`, or an attribute set whose `outPath` is one of them, such as a pinned dependency.\n"
    else
      "";

  takes = builtins.concatLists [
    (if holds == [ ] then [ ] else [ "holds ${joined (builtins.map showHeld holds)}" ])
    (if publishes == [ ] then [ ] else [ "publishes ${joined (builtins.map showPublished publishes)}" ])
  ];
in
if src == null then
  ''
    ${context}: ${what} has no `${key}` ecosystem source.
    ${remedies}
  ''
else if lacks == [ ] then
  null
else
  ''
    ${context}: the `${key}` ecosystem source of ${what} ${joined lacks}.
    The source is ${source}${location}.
    ${sourceForms}The `${key}` key takes a source that ${joined takes}.
    ${remedies}
  ''
