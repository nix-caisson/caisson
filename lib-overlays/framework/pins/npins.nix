# SPDX-License-Identifier: MIT
#
# npins' sources.json, read as data, and the fetch each pin needs.
# The fetches are those npins' generated default.nix performs with
# the builtin fetchers, so a pin read here is the tree npins would
# give. Only format version 8 is read, the version npins writes and
# its generated default.nix accepts.
#
# `describe` is pure (JSON to descriptors); `fetch` fetches one
# descriptor; `override` reads the environment variable that replaces
# a pin's tree with a local path, as that default.nix does. Builtins
# only.
let

  supportedVersion = 8;

  # npins records hashes as SRI strings in version 8; anything else is
  # converted, so `narHash` is SRI, as on a flake input.
  toSri =
    hash:
    if builtins.match "[a-z0-9]+-.*" hash != null then
      hash
    else
      builtins.convertHash {
        inherit hash;
        hashAlgo = "sha256";
        toHashFormat = "sri";
      };

  repositoryUrl =
    name: repository:
    if repository.type == "Git" then
      repository.url
    else if repository.type == "GitHub" then
      "https://github.com/${repository.owner}/${repository.repo}.git"
    else if repository.type == "GitLab" then
      "${repository.server}/${repository.repo_path}.git"
    else if repository.type == "Forgejo" then
      "${repository.server}/${repository.owner}/${repository.repo}.git"
    else
      builtins.throw "caisson:pins.npins: pin `${name}` names a repository of type `${repository.type}`, which is not supported";

  # The store name npins' generated default.nix gives a git fetch: the
  # last path segment of the repository URL, and the first seven
  # characters of a hexadecimal revision after a dash. The segment
  # keeps a `.git` suffix, since npins' pattern matches it greedily.
  # A tarball fetch passes no name and takes the default name of
  # `builtins.fetchTarball`, `source`. A file fetch passes no name and
  # takes the default name of `builtins.fetchurl`, the last path
  # segment of the URL, such as `six-1.16.0.tar.gz`.
  gitName =
    url: rev:
    let
      matched = builtins.match "^.*/([^/]*)(\\.git)?$" url;
      short = builtins.substring 0 7 rev;
      appendShort = if builtins.match "[a-f0-9]*" rev != null then "-${short}" else "";
    in
    "${if matched == null then "source" else builtins.head matched}${appendShort}";

  # One descriptor per pin:
  #
  #   type      the npins pin type
  #   url       the repository or URL the pin names
  #   rev       the revision, for a git pin
  #   hash      the hash npins recorded, as written
  #   narHash   that hash as SRI, when it is the hash of an unpacked
  #             tree (every pin but a file that is not unpacked)
  #   fetch     what `fetch` does: { tarball = { url; sha256; }; },
  #             { git = { url; rev; narHash; submodules; name; }; } or
  #             { file = { url; sha256; }; }
  describePin =
    name: spec:
    let
      type = spec.type or (builtins.throw "caisson:pins.npins: pin `${name}` has no type");
      tree = fetch: {
        narHash = toSri spec.hash;
        inherit fetch;
      };
      file = url: {
        fetch.file = {
          inherit url;
          sha256 = spec.hash;
        };
      };
    in
    {
      inherit type;
      inherit (spec) hash;
    }
    // (
      if type == "Git" || type == "GitRelease" then
        let
          url = repositoryUrl name spec.repository;
          submodules = spec.submodules or false;
        in
        {
          inherit url;
          rev = spec.revision;
        }
        // tree (
          if (spec.url or null) != null && !submodules then
            {
              tarball = {
                url = spec.url;
                sha256 = spec.hash;
              };
            }
          else
            {
              git = {
                inherit url submodules;
                rev = spec.revision;
                narHash = spec.hash;
                name = gitName url spec.revision;
              };
            }
        )
      else if type == "Channel" then
        {
          inherit (spec) url;
        }
        // tree {
          tarball = {
            inherit (spec) url;
            sha256 = spec.hash;
          };
        }
      else if type == "Url" || type == "MutableUrl" then
        {
          inherit (spec) url;
        }
        // (
          if spec.unpack or true then
            tree {
              tarball = {
                inherit (spec) url;
                sha256 = spec.hash;
              };
            }
          else
            file spec.url
        )
      else if type == "PyPi" then
        {
          inherit (spec) url;
        }
        // file spec.url
      else
        builtins.throw ''
          caisson:pins.npins: pin `${name}` is of type `${type}`, which the
          builtin fetchers cannot produce (the supported types are Git,
          GitRelease, Channel, Url, MutableUrl and PyPi).
        ''
    );

  describe =
    what: data:
    if (data.version or null) == supportedVersion then
      builtins.mapAttrs describePin (data.pins or { })
    else
      builtins.throw ''
        caisson:${what} reads an npins sources.json of format version
        ${
          builtins.toString (data.version or "none")
        }, and only version ${builtins.toString supportedVersion} is supported.
        Run `npins upgrade`.
      '';

  fetch =
    descriptor:
    let
      how = descriptor.fetch;
    in
    if how ? tarball then
      { outPath = builtins.fetchTarball how.tarball; }
    else if how ? git then
      builtins.fetchGit how.git
    else
      { outPath = builtins.fetchurl how.file; };

  # The tree that replaces the pin `name`, { outPath; }, or null when
  # nothing replaces it. npins' generated default.nix reads a local path
  # from the environment variable NPINS_OVERRIDE_<name>, each byte of
  # the name that is not an ASCII letter or digit written as `_`, and
  # traces the replacement when `outPath` is read. An absolute value is
  # that path; any other value is relative to the directory in PWD.
  # `outPath` is a path, not copied to the store, and the pin is not
  # fetched. `builtins.getEnv` gives "" in a pure evaluation, so a pure
  # evaluation is never overridden.
  override =
    name:
    let
      saneName = builtins.concatStringsSep "" (
        builtins.genList (
          i:
          let
            c = builtins.substring i 1 name;
          in
          if builtins.match "[a-zA-Z0-9]" c == null then "_" else c
        ) (builtins.stringLength name)
      );
      envVarName = "NPINS_OVERRIDE_${saneName}";
      ersatz = builtins.getEnv envVarName;
      message = "Overriding path of \"${name}\" with \"${ersatz}\" due to set \"${envVarName}\"";
    in
    if ersatz == "" then
      null
    else
      {
        outPath = builtins.trace message (
          if builtins.substring 0 1 ersatz == "/" then
            /. + ersatz
          else
            /. + builtins.getEnv "PWD" + "/${ersatz}"
        );
      };

in
{
  inherit
    describe
    fetch
    override
    supportedVersion
    ;
}
