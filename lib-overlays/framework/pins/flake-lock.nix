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
        caisson:${what} reads a flake.lock of version ${builtins.toString lock.version},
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
                  caisson:${reader}: in `${file}`, ${followsOf inner spec}, and ${
                    if at.path == [ ] then "the flake" else "the input ${showPath at.path}"
                  } has no input `${step}`.
                ''
              else if builtins.elem next seen then
                builtins.throw ''
                  caisson:${reader}: in `${file}`, ${followsOf inner spec}, and the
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
  # has a renderer (it needs the flakes feature); otherwise renders the
  # common forms the same way.
  refToString =
    ref: if builtins ? flakeRefToString then builtins.flakeRefToString ref else renderRef ref;

  query =
    attrs:
    let
      value =
        v:
        if v == true then
          "1"
        else if v == false then
          "0"
        else
          builtins.toString v;
      pairs = builtins.map (n: "${n}=${value attrs.${n}}") (builtins.attrNames attrs);
    in
    if pairs == [ ] then "" else "?" + builtins.concatStringsSep "&" pairs;

  renderRef =
    ref:
    let
      type = ref.type or null;
      rest = builtins.removeAttrs ref;
    in
    if type == "github" || type == "gitlab" || type == "sourcehut" then
      "${type}:${ref.owner}/${ref.repo}"
      + (
        if ref ? rev then
          "/${ref.rev}"
        else if ref ? ref then
          "/${ref.ref}"
        else
          ""
      )
      + query (rest [
        "type"
        "owner"
        "repo"
        "ref"
        "rev"
      ])
    else if type == "git" then
      "git+${ref.url}"
      + query (rest [
        "type"
        "url"
      ])
    else if type == "path" then
      "path:${ref.path}"
      + query (rest [
        "type"
        "path"
      ])
    else if type == "indirect" then
      "flake:${ref.id}"
      + (if ref ? ref then "/${ref.ref}" else "")
      + (if ref ? rev then "/${ref.rev}" else "")
    else if type == "tarball" || type == "file" then
      ref.url
    else
      builtins.throw "caisson:cannot render a flake reference of type `${builtins.toString type}`";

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
