# SPDX-License-Identifier: MIT
#
# The flake lock file, read as data: what each of a flake's inputs is
# locked to, following `follows` the way Nix and flake-compat do. The
# flake pin readers use it: `pins.flake` for the refs and locked
# hashes the lock records (the trees themselves come from Nix), and
# `pins.flake-compat` for everything, fetching what it describes.
#
# Pure: nothing here fetches or imports a flake. Builtins only.
let

  # The lock of a flake directory, or null when the flake has none (a
  # flake without inputs need not have a lock).
  readLock =
    dir:
    let
      file = dir + "/flake.lock";
    in
    if builtins.pathExists file then builtins.fromJSON (builtins.readFile file) else null;

  checkVersion =
    what: lock:
    if lock.version >= 5 && lock.version <= 7 then
      lock
    else
      builtins.throw ''
        lib.caisson.${what} reads a flake.lock of version ${builtins.toString lock.version},
        and only versions 5 to 7 are supported. Relock it with a current Nix
        (`nix flake lock`).
      '';

  # The lock node that an input lands on, as Nix and flake-compat
  # resolve it. The input is the input `name` of the lock node
  # `holder`, and its spec in the lock is either a node name or, for a
  # `follows`, a path of input names. The path starts at the root node,
  # the flake itself, and steps into the inputs of each node it
  # reaches, so the empty path, `follows = ""`, lands on the root node.
  # An input that a path steps through may be a `follows` itself, and
  # it is resolved the same way. A path that steps into an input that
  # does not exist throws, and so do follows paths that lead back to
  # an input they started from. Each error names the input, `reader`,
  # the function that reads the lock, and `file`, the lock file.
  resolveInput =
    { reader, file }:
    lock: holder: name:
    let
      labelOf =
        key:
        if key.holder == lock.root then
          "the input `${key.name}`"
        else
          "the input `${key.name}` of the lock node `${key.holder}`";
      showPath = path: "`${builtins.concatStringsSep "/" path}`";
      key = { inherit holder name; };
      declared = (lock.nodes.${holder}.inputs or { }).${name};
      # The input that is resolved and its follows path, and the
      # follows path of the input `inner` that the resolution steps
      # through, where it steps through one.
      followsOf =
        inner: spec:
        "${labelOf key} follows ${showPath declared}${
          if inner == key then "" else ", through ${labelOf inner}, which follows ${showPath spec}"
        }";
      # The node that `spec`, the spec of the input `inner`, lands on.
      # `seen` holds the inputs whose follows paths led here, `inner`
      # among them.
      resolve =
        seen: inner: spec:
        if !builtins.isList spec then
          spec
        else
          (builtins.foldl'
            (
              at: step:
              let
                inputs = lock.nodes.${at.node}.inputs or { };
                next = {
                  holder = at.node;
                  name = step;
                };
                through = at.path ++ [ step ];
              in
              if !(inputs ? ${step}) then
                builtins.throw ''
                  lib.caisson.${reader}: in `${file}`, ${followsOf inner spec}, and ${
                    if at.path == [ ] then "the flake" else "the input ${showPath at.path}"
                  } has no input `${step}`.
                ''
              else if builtins.elem next seen then
                builtins.throw ''
                  lib.caisson.${reader}: in `${file}`, ${followsOf inner spec}, and the
                  follows paths of ${builtins.concatStringsSep ", " (builtins.map labelOf (seen ++ [ next ]))}
                  form a cycle.
                ''
              else
                {
                  node = resolve (seen ++ [ next ]) next inputs.${step};
                  path = through;
                }
            )
            {
              node = lock.root;
              path = [ ];
            }
            spec
          ).node;
    in
    resolve [ key ] key declared;

  # One descriptor per input of the root node:
  #
  #   node       the lock node the input lands on, the root node for an
  #              input that follows the flake itself
  #   follows    the path of input names from the root, for an input
  #              declared as a `follows`; absent otherwise
  #   locked     the node's `locked` attrs (what a fetch reproduces)
  #   original   the node's `original` attrs (the ref as written), empty
  #              for the root node
  #   flake      whether the input is a flake (`flake = false` inputs
  #              are plain source trees)
  #   relative   whether the node is a relative `path:` input, located
  #              inside its parent's tree rather than fetched
  #   parent     for a relative node, the path of input names from the
  #              root to the node whose tree it lies in ([ ] for the
  #              root itself)
  #
  # `context` is the `{ reader; file; }` that the errors of the
  # resolution name (`resolveInput`).
  descriptors =
    context: lock:
    let
      rootNode = lock.nodes.${lock.root};
    in
    builtins.mapAttrs (
      name: spec:
      let
        nodeName = resolveInput context lock lock.root name;
        node = lock.nodes.${nodeName};
        locked = node.locked or { };
      in
      {
        node = nodeName;
        inherit locked;
        original = node.original or { };
        flake = node.flake or true;
        relative = (locked.type or null) == "path" && builtins.substring 0 1 (locked.path or "/") != "/";
        parent = node.parent or [ ];
      }
      // (if builtins.isList spec then { follows = spec; } else { })
    ) (rootNode.inputs or { });

  # A flake reference rendered as a string, from the `original` attrs
  # of a lock node. Uses the evaluator's renderer where the evaluator
  # has a renderer (it needs the flakes feature); otherwise renders it
  # with `renderRef`, which writes the same string.
  refToString =
    ref: if builtins ? flakeRefToString then builtins.flakeRefToString ref else renderRef ref;

  # Every byte from 1 to 255 that occurs in a UTF-8 string, by its value,
  # as a string of that byte, and each such string by its value. A byte
  # below 192 is cut from the UTF-8 encoding of the code point of that
  # value: the byte itself below 128, the second byte from 128 to 191.
  # A leading byte (194 to 244) is cut from a code point whose encoding
  # begins with it. A code point is written as a JSON escape, a pair of
  # surrogates above U+FFFF.
  byteStrings =
    let
      hexDigits = "0123456789abcdef";
      hex4 =
        n:
        builtins.concatStringsSep "" (
          builtins.map
            (shift: builtins.substring (builtins.div n shift - 16 * builtins.div n (shift * 16)) 1 hexDigits)
            [
              4096
              256
              16
              1
            ]
        );
      json = escape: builtins.fromJSON "\"${escape}\"";
      codePoint = n: json "\\u${hex4 n}";
      byteOf =
        value:
        if value < 128 then
          codePoint value
        else if value < 192 then
          builtins.substring 1 1 (codePoint value)
        else if value < 224 then
          builtins.substring 0 1 (codePoint ((value - 192) * 64))
        else if value < 240 then
          builtins.substring 0 1 (codePoint (if value == 224 then 2048 else (value - 224) * 4096))
        else
          builtins.substring 0 1 (
            json "\\u${hex4 (if value == 244 then 56256 else 55296 + (value - 240) * 256)}\\udc00"
          );
      valid = value: value > 0 && value != 192 && value != 193 && value < 245;
    in
    builtins.listToAttrs (
      builtins.map (value: {
        name = builtins.toString value;
        value = byteOf value;
      }) (builtins.filter valid (builtins.genList (i: i) 256))
    );
  byteValues = builtins.listToAttrs (
    builtins.map (value: {
      name = byteStrings.${value};
      value = builtins.fromJSON value;
    }) (builtins.attrNames byteStrings)
  );

  # `string` with every byte that is neither a letter, a digit, one of
  # `-._~`, nor one of the bytes of `keep` written as `%` and its value
  # in two uppercase hexadecimal digits, as Nix writes a flake
  # reference.
  percentEncode =
    keep: string:
    let
      hex = "0123456789ABCDEF";
      kept = builtins.match "[A-Za-z0-9._~${keep}-]";
      encode =
        byte:
        if kept byte != null then
          byte
        else
          let
            value = byteValues.${byte};
          in
          "%"
          + builtins.substring (builtins.div value 16) 1 hex
          + builtins.substring (value - 16 * builtins.div value 16) 1 hex;
    in
    builtins.concatStringsSep "" (
      builtins.genList (i: encode (builtins.substring i 1 string)) (builtins.stringLength string)
    );

  # `string` with every `%` and two hexadecimal digits read as the byte
  # they write.
  percentDecode =
    string:
    let
      digitValues = {
        a = 10;
        b = 11;
        c = 12;
        d = 13;
        e = 14;
        f = 15;
        A = 10;
        B = 11;
        C = 12;
        D = 13;
        E = 14;
        F = 15;
      };
      digit = d: digitValues.${d} or (builtins.fromJSON d);
      byteOf =
        pair:
        byteStrings.${
          builtins.toString (16 * digit (builtins.substring 0 1 pair) + digit (builtins.substring 1 1 pair))
        };
    in
    builtins.concatStringsSep "" (
      builtins.map (part: if builtins.isList part then byteOf (builtins.head part) else part) (
        builtins.split "%([0-9A-Fa-f]{2})" string
      )
    );

  # The query of a flake reference, `?` and its parameters sorted by
  # name and percent-encoded, or "" for none. A parameter is a string,
  # an integer, or true, which is written `1`.
  query =
    attrs:
    let
      encode = percentEncode ":@/?";
      value = v: if v == true then "1" else builtins.toString v;
      pairs = builtins.map (n: "${encode n}=${encode (value attrs.${n})}") (builtins.attrNames attrs);
    in
    if pairs == [ ] then "" else "?" + builtins.concatStringsSep "&" pairs;

  # A URL as `{ base; parameters; fragment; }`: the URL up to its query,
  # the parameters of its query, decoded, and its fragment with its `#`
  # ("" for none). A URL that is an absolute path is a `file:` URL.
  splitURL =
    url:
    let
      absolute = if builtins.substring 0 1 url == "/" then "file://" + url else url;
      fragmentParts = builtins.match "([^#]*)(#.*)?" absolute;
      fragment = builtins.elemAt fragmentParts 1;
      queryParts = builtins.match "([^?]*)(\\?(.*))?" (builtins.head fragmentParts);
      queryString = builtins.elemAt queryParts 2;
      pairs =
        if queryString == null || queryString == "" then
          [ ]
        else
          builtins.filter builtins.isString (builtins.split "&" queryString);
      parameterOf =
        pair:
        let
          nameValue = builtins.match "([^=]*)(=(.*))?" pair;
          value = builtins.elemAt nameValue 2;
        in
        {
          name = percentDecode (builtins.head nameValue);
          value = if value == null then "" else percentDecode value;
        };
    in
    {
      base = builtins.head queryParts;
      parameters = builtins.listToAttrs (builtins.map parameterOf pairs);
      fragment = if fragment == null then "" else fragment;
    };

  # The attributes of `ref` named in `names`, less those that are false.
  present =
    names: ref:
    let
      named = builtins.intersectAttrs (builtins.listToAttrs (
        builtins.map (name: {
          inherit name;
          value = null;
        }) names
      )) ref;
    in
    builtins.removeAttrs named (
      builtins.filter (name: named.${name} == false) (builtins.attrNames named)
    );

  # `prefix` and `url` with `parameters` added to the parameters of its
  # query, a parameter of `parameters` replacing one of the same name.
  renderURL =
    prefix: url: parameters:
    let
      split = splitURL url;
    in
    prefix + split.base + query (split.parameters // parameters) + split.fragment;

  # A flake reference rendered as a string, from attrs such as the
  # `original` of a lock node, as `builtins.flakeRefToString` renders
  # it, for each type of input a lock records: `indirect`, `path`,
  # `git`, `mercurial`, `tarball`, `file`, `github`, `gitlab`, and
  # `sourcehut`. Each type writes the parameters Nix writes for it, and
  # every type writes `dir`. A Boolean parameter is written where it is
  # true. A mercurial reference is `hg+` and its URL, with `ref`, `rev`,
  # and `dir`, as the versions of Nix that fetch mercurial write it.
  renderRef =
    ref:
    let
      type = ref.type or null;
      encodePath = percentEncode ":@/";
      # An owner or repository keeps no `/`: a GitLab subgroup owner
      # `veloren/dev` renders `veloren%2Fdev`.
      encodeSegment = percentEncode ":@";
    in
    if type == "github" || type == "gitlab" || type == "sourcehut" then
      "${type}:${encodeSegment ref.owner}/${encodeSegment ref.repo}"
      + (
        if ref ? rev then
          "/${ref.rev}"
        else if ref ? ref then
          "/${percentEncode "" ref.ref}"
        else
          ""
      )
      + query (
        present [
          "host"
          "narHash"
          "dir"
        ] ref
      )
    else if type == "git" then
      renderURL (if builtins.substring 0 6 ref.url == "git://" then "" else "git+") ref.url (
        present [
          "ref"
          "rev"
          "shallow"
          "submodules"
          "lfs"
          "exportIgnore"
          "verifyCommit"
          "publicKey"
          "keytype"
          "dir"
        ] ref
      )
    else if type == "mercurial" then
      renderURL "hg+" ref.url (
        present [
          "ref"
          "rev"
          "dir"
        ] ref
      )
    else if type == "path" then
      "path:${encodePath ref.path}"
      + query (
        builtins.removeAttrs ref [
          "type"
          "path"
        ]
      )
    else if type == "indirect" then
      "flake:${encodePath ref.id}"
      + (if ref ? ref then "/${percentEncode "" ref.ref}" else "")
      + (if ref ? rev then "/${ref.rev}" else "")
      + query (present [ "dir" ] ref)
    else if type == "tarball" || type == "file" then
      renderURL "" ref.url (
        present [
          "narHash"
          "dir"
        ] ref
      )
    else
      builtins.throw "lib.caisson.pins cannot render a flake reference of type `${builtins.toString type}`";

in
{
  inherit
    readLock
    checkVersion
    descriptors
    resolveInput
    refToString
    renderRef
    ;
}
