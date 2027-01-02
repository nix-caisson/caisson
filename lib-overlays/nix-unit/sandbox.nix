# SPDX-License-Identifier: MIT
#
# The expression nix-unit evaluates inside the build sandbox of the
# check `unit` of a nix-unit configuration. Nix runs the builder of a
# derivation in a sandbox without network access, so nothing in this
# file may fetch: no pin reader runs here, and every source is a store
# path that the derivation names as a dependency.
#
# `data` is the JSON file the nix-unit integration writes
# (lib-overlays/nix-unit/default.nix), which holds:
#
# - `callFlake`, the store path of caisson's call-flake.nix, and
#   `core`, the store path of the caisson-core source that composed
#   the library;
# - `nodes`, every pinned source the library and the configuration
#   reach, by an identifier: its store path, whether it is a flake, its
#   inputs, each an identifier or a position on the chain of flakes
#   that leads to it, whether it is closed, its source information
#   (`rev`, `narHash` and the like), and the store path of that source
#   information where it is not the store path of the source;
# - `composition`, what the mkLib call that composed the library
#   declared, with each registry entry named by the file it was
#   registered from;
# - `pins`, the names of the `pin` of each dependency of the library,
#   each project, and each dependency of the nix-unit configuration
#   that has one;
# - `dependencies`, the dependencies of the nix-unit configuration,
#   `tests`, the file nix-unit reads, and `what`, the nix-unit
#   configuration as messages name it.
#
# A source that is a flake is evaluated again here with `callFlake`,
# over its inputs, so a registration that uses the outputs of a flake
# gets the same outputs here. The library is composed again with
# mkLib of that caisson-core from the same declaration, and the file of
# the tests is called with it.
{ data }:
let
  spec = builtins.fromJSON (builtins.readFile data);

  callFlake = import spec.callFlake;

  # Each source, as Nix hands a flake its inputs: a flake as its
  # outputs with its source information, `inputs`, `outPath` and
  # `sourceInfo`, and a source that is no flake as its source
  # information, `sourceInfo` and `outPath`, as call-flake.nix of Nix
  # gives it. The `outPath` of `sourceInfo` is the tree the source lies
  # in, which is the source itself unless the source is a relative path
  # input or a subdirectory `dir` of that tree. `chain` is the list of
  # flakes that leads to the node, nearest first. An input of the node
  # that is `back` is the flake at that position of the chain, the node
  # itself at 0.
  sourceOf =
    chain: id:
    let
      node = spec.nodes.${id};
      sourceInfo = node.info // {
        outPath = if node.sourceInfoPath == null then node.path else node.sourceInfoPath;
      };
      within = [ source ] ++ chain;
      source =
        if node.flake then
          callFlake {
            src = node.path;
            inputs = builtins.mapAttrs (
              _: edge: if edge ? back then builtins.elemAt within edge.back else nodeOf within edge.id
            ) node.inputs;
            sourceInfo = node.info // {
              inherit sourceInfo;
            };
          }
        else
          sourceInfo
          // {
            inherit sourceInfo;
            outPath = node.path;
          };
    in
    source;

  # A closed node reaches no flake above it, so every chain gives it the
  # same source, which is evaluated once.
  closed = builtins.mapAttrs (id: _: sourceOf [ ] id) spec.nodes;

  nodeOf = chain: id: if spec.nodes.${id}.closed then closed.${id} else sourceOf chain id;

  # The sources of `ids`, by name, each that had a `pin` outside the
  # sandbox with a `pin` of the same names (`pinNames`, by name), every
  # one of which fails when forced: no pin reader runs here.
  sourcesOf =
    pinNames: ids:
    builtins.mapAttrs (
      name: id:
      let
        source = closed.${id};
        names = pinNames.${name} or null;
      in
      if names == null then
        source
      else
        source
        // {
          pin = builtins.listToAttrs (
            builtins.map (field: {
              name = field;
              value = throw ''
                caisson.nix-unit: a nix-unit test of ${spec.what} used `pin.${field}` of the source `${name}`.
                nix-unit runs the tests in the build sandbox, where no pin reader runs, so pins
                are not available there: each source is the store path its pin resolved to
                outside the sandbox. Test what a pin holds outside the nix-unit configuration.
              '';
            }) names
          );
        }
    ) ids;

  inherit (spec) composition;

  core = import spec.core;

  given = name: value: if value == null then { } else { ${name} = value; };

  # A module of the configuration that declares the nix-unit
  # configuration receives the library with its evaluation manifest
  # filled in. That manifest holds the evaluation of the configuration,
  # the configurations above it, and those nested in it. The record
  # holds none of them, so the library here has an evaluation manifest
  # that throws when it is forced.
  evalManifest = throw ''
    caisson.nix-unit: a nix-unit test of ${spec.what} used `lib.caisson.evalManifest`.
    nix-unit runs the tests in the build sandbox over the library composed again
    from its record. The evaluation manifest of the library holds the evaluation of
    the configuration that declares the nix-unit configuration, the configurations
    above it, and those nested in it. The record holds no evaluation, so the library
    in the sandbox has no evaluation manifest. Test what that evaluation holds with
    a check of the configuration that declares the nix-unit configuration.
  '';

  # The dependencies of the library. mkLib forces the `pin.follows` of a
  # dependency that `upgrades` names where its `upgrade` is forced, since
  # it refuses an entry for an input declared as a `follows`. The record
  # forced the `upgrade` of each such dependency outside the sandbox, so
  # none of them follows another input, and its `pin.follows` is null
  # here.
  libDependencies = builtins.mapAttrs (
    name: source:
    if composition.upgrades ? ${name} && (source.pin or { }) ? follows then
      source
      // {
        pin = source.pin // {
          follows = null;
        };
      }
    else
      source
  ) (sourcesOf spec.pins.libDependencies composition.dependencies);

  composed = core.mkLib (
    {
      dependencies = libDependencies;
      root =
        if composition.root == null then
          null
        else
          # The sandbox holds the store copy of the root, so the root's
          # `path` is the place in that copy that the record names, as a
          # path value, and null where the root outside has none.
          composition.root.info
          // {
            outPath = composition.root.storePath;
            path = if composition.root.path == null then null else /. + composition.root.path;
          };
      # The registry entries, each made from the file it was registered
      # from by the constructor of the library, as the directory readers
      # of caisson-core make them (`mkModules`, `mkLibOverlays`,
      # `mkPkgOverlays`, `mkEvalDataDirs`).
      libOverlays = lib: builtins.mapAttrs (_: lib.caisson-core.mkLibOverlay) composition.libOverlays;
      modules =
        lib:
        builtins.mapAttrs (
          class: builtins.mapAttrs (_: lib.caisson-core.mkModule class)
        ) composition.modules;
      configs =
        lib:
        builtins.mapAttrs (
          integration: builtins.mapAttrs (_: lib.caisson-core.mkModule integration)
        ) composition.configs;
      pkgOverlays = lib: builtins.mapAttrs (_: lib.caisson-core.mkPkgOverlay) composition.pkgOverlays;
      # An eval data directory registered as a path is the directory, as
      # `mkEvalDataDir` makes it, and one registered as a string is the
      # same string with the same context. A source directory is copied
      # to the store under the name of the store path it had, which
      # gives that store path, and one registered as a path is that
      # path.
      evalDataDirs =
        lib:
        builtins.mapAttrs (
          _:
          builtins.mapAttrs (
            _: entry:
            if entry.string then
              builtins.appendContext entry.file entry.context
            else
              lib.caisson-core.mkEvalDataDir (/. + entry.file)
          )
        ) composition.evalDataDirs;
      sourceDirs =
        _lib:
        builtins.mapAttrs (
          _:
          builtins.mapAttrs (
            _: entry:
            if entry.name == null then
              /. + entry.path
            else
              builtins.path {
                path = /. + entry.path;
                inherit (entry) name;
              }
              + entry.below
          )
        ) composition.sourceDirs;
      # The lib overlays the library applied, by registry name, in the
      # order it applied them.
      libOverlayImports =
        lib:
        builtins.map (name: lib.caisson-core.libManifest.libOverlays.${name}) composition.libOverlayImports;
    }
    // given "name" composition.name
    // given "systems" composition.systems
    // (
      if composition.projects == { } then
        { }
      else
        {
          projects = _dependencies: sourcesOf spec.pins.projects composition.projects;
        }
    )
    // (
      # The default updaters `upgrades` declared, which mkLib records
      # again. The position of each is the position of this attribute.
      if composition.upgrades == { } then { } else { inherit (composition) upgrades; }
    )
    // (
      if composition.defaultEcosystemSrc == { } then
        { }
      else
        {
          defaultEcosystemSrc =
            dependencies: builtins.mapAttrs (_: name: dependencies.${name}) composition.defaultEcosystemSrc;
        }
    )
    // (
      if composition.pkgSets == [ ] then
        { }
      else
        {
          # The package configs keep their names. Their declarations
          # are functions, which the record does not hold, so a test
          # that uses a package config fails with this message.
          pkgSets =
            _lib:
            builtins.listToAttrs (
              builtins.map (name: {
                inherit name;
                value = throw ''
                  caisson.nix-unit: a nix-unit test used the package config `${name}` of the library.
                  nix-unit runs the tests in the build sandbox over the library composed again
                  from its record, and the record holds no declaration of a package config.
                '';
              }) composition.pkgSets
            );
        }
    )
  );

  lib = composed.caisson-core.withManifests { inherit evalManifest; };

  suite = import spec.tests;
in
suite {
  inherit lib;
  manifest = lib.caisson-core.libManifest;
  dependencies = sourcesOf spec.pins.dependencies spec.dependencies;
}
