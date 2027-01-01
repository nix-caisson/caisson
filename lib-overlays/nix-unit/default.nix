# SPDX-License-Identifier: MIT
#
# The nix-unit integration: it owns the `nixUnit` class, the class of
# the modules of a nix-unit configuration. A nix-unit configuration
# names a file of unit tests, `tests`, and the nix-unit program that
# runs them, `package` (modules/nixUnit/core). The file is a function
# that returns nix-unit's suite: an attribute set of test cases whose
# names begin with `test`, each an `expr` and its `expected` value.
#
# A nix-unit configuration is evaluated per system, once for each
# system its parent evaluates its children for. Its default check
# `unit`, of the category `unit`, runs nix-unit over the file in a
# derivation. A nix-unit configuration is published in no output
# attribute set: it leaves the flake as its check alone.
#
# nix-unit runs inside the build sandbox, where Nix can fetch nothing,
# and it evaluates the file there. The file receives `lib`, the library
# a module of the configuration that declares the nix-unit
# configuration receives, `manifest`, the manifest of that library,
# and `dependencies`, the pinned dependencies of the nix-unit
# configuration. A library cannot be handed from this evaluation to the
# evaluation in the sandbox, so the check composes the library again
# there, from its record:
#
# - Every source the library and the configuration reach, the
#   dependencies, the projects and the inputs of each, is named by its
#   store path and its source information. A source that is a flake is
#   evaluated again with caisson's `callFlake` over its inputs, and a
#   source that is no flake is its source information with `sourceInfo`
#   and `outPath`, as Nix gives it (sandbox.nix). No pin reader
#   runs in the sandbox, because a pin reader calls `fetchTree`, which
#   downloads a source even when the source is already in the store.
#   The record names the fields of the `pin` of each source.
# - The root of the library is named by its store path and its source
#   information, every field of the root null included. A file under
#   the root's `path` where that is not its store path, such as the
#   directory in the git working tree that `roots.git` gives, is named
#   at the same position in the root's store path, as mkLib states a
#   pin directory under `path`. In the sandbox the root's `path` is a
#   path value in the root's store path: `path` itself where it lies in
#   the store path, the store path where `path` is another directory,
#   and null where `path` is null.
# - The default updaters that `upgrades` declared are recorded, and the
#   sandbox declares them again, so the manifest records the position
#   of each in sandbox.nix.
# - Every registry entry of the library is named by the file it was
#   registered from, and the sandbox registers it again from that file
#   with the constructor that caisson-core's directory readers use.
#   An eval data directory is the directory itself, named as such a
#   file is: one registered as a path is a path in the sandbox, and one
#   registered as a string is the same string with the same context. A
#   source directory is a copy in the store, named by its
#   store path and the name of that store path, and the sandbox copies
#   it to the store again under that name, which gives the same store
#   path.
# - The lib overlays applied are named by registry name, in the order
#   the library applied them.
#
# The library composed in the sandbox differs from the library of a
# module of the declaring configuration in three places, and a test
# that uses any of them fails with a message that names it:
#
# - The record does not hold the declarations of the package configs of
#   the library, which are functions, so the library has the names of
#   its package configs and no package config.
# - The record does not hold the pins of the sources, and no pin reader
#   runs in the sandbox, so each source that has a `pin` has the names
#   of its pin and no pin. This holds for the dependencies and the projects of
#   the library and for the dependencies of the nix-unit configuration.
#   A dependency of the library that `upgrades` names has `pin.follows`
#   null: the record forces its `upgrade`, which mkLib refuses for an
#   input declared as a `follows`.
# - The record holds no evaluation, so the library has no evaluation
#   manifest, `lib.caisson-core.evalManifest`. That manifest holds the
#   evaluation of the declaring configuration, the configurations above
#   it, and those nested in it. Evaluating them again in the sandbox
#   takes the arguments of every configuration from the top configuration
#   down, which are functions and modules, and the pin reader of the
#   top configuration, which fetches.
#
# The check refuses at evaluation, with a message that names what it
# refuses:
#
# - a registry entry that was given as a value, with no file to
#   register it from again; register it from a file, as the directory
#   readers of caisson-core do;
# - a file outside the Nix store, which is not in the sandbox; evaluate
#   the top configuration as a flake, whose files Nix copies to the store, or
#   move the file into a source the top configuration pins;
# - a file in the working tree of the root that the root's store copy
#   does not hold, such as a file git does not track; track it in git;
# - a source directory that a derivation built, which no copy of a
#   directory gives; register the directory with
#   `lib.caisson-core.mkSourceDir`;
# - a `defaultEcosystemSrc` that returns a source that is none of the
#   dependencies of the library;
# - a project with no `outPath`, such as the top configuration that
#   `import dependencies.<name>` returns; select the project from the
#   dependencies of a flake pin reader (`pins.flake` or
#   `pins.flake-compat`), which hands over the flake with its source
#   tree.
{
  mkLibOverlay,
  ...
}:
{

  imports = [
    # The library of nixpkgs, which this overlay calls through the
    # composed library, imported by key so it is composed wherever
    # this is.
    ((mkLibOverlay ../nixpkgs-lib) // { key = "nixpkgs-lib"; })
    # What an integration is written from, imported by key so it is
    # composed wherever this integration is.
    ((mkLibOverlay ../integrations) // { key = "integrations"; })
  ];

  overlay =
    final: prev:
    let
      context = "caisson.nix-unit";

      # The source information of a flake, which the sandbox gives the
      # flake again as Nix gives it to `self` of the flake.
      sourceInfoNames = [
        "rev"
        "shortRev"
        "lastModified"
        "lastModifiedDate"
        "narHash"
        "dirtyRev"
        "dirtyShortRev"
        "revCount"
        "submodules"
      ];

      sourceInfoOf =
        source:
        if builtins.isAttrs source then
          final.filterAttrs (
            _: value: builtins.isString value || builtins.isInt value || builtins.isBool value
          ) (builtins.intersectAttrs (final.genAttrs sourceInfoNames (_: null)) source)
        else
          { };

      # What the sandbox uses, from the lib the configuration is
      # evaluated with and its manifest.
      sandboxDataOf =
        {
          lib,
          manifest,
          what,
          tests,
        }:
        let
          libManifest = lib.caisson-core.libManifest;
          root = libManifest.root or null;
          rootString =
            if root == null then null else builtins.unsafeDiscardStringContext (toString root.outPath);
          # The root's `path` where it is not the root's store path, as
          # the directory in the git working tree that `roots.git`
          # names, or null.
          workingTreeString =
            let
              path = if root == null then null else root.path or null;
            in
            if path == null || toString path == rootString then null else toString path;

          # A file as the sandbox names it: a string that carries the
          # store path holding the file as its context, so the
          # derivation that writes the string depends on that store path.
          # A file inside the root of the top configuration is named under the
          # store path of the root. A file inside the working tree of the
          # root is named at the same position under the store path of
          # the root, as mkLib states a pin directory inside it, and a
          # file the root's copy does not hold is refused. Any other file
          # in the store is named under the store path its name begins
          # with.
          #
          # Nix copies a flake source to the store when a derivation
          # depends on it, so a source can be read in an evaluation before
          # it is in the store. The store path a file names gets its
          # context from Nix: a string keeps the context it carries, and a
          # path or a string without context is named through
          # `builtins.path` over the store path that holds it, under the
          # name of that store path, which gives the same store path.
          inStore =
            entry: file:
            let
              string = toString file;
              plain = builtins.unsafeDiscardStringContext string;
              parts = final.splitString "/" plain;
              storePath = builtins.concatStringsSep "/" (final.take 4 parts);
              below = builtins.substring (builtins.stringLength storePath) (builtins.stringLength plain) plain;
              storePathOf =
                path: if toString (dirOf path) == builtins.storeDir then path else storePathOf (dirOf path);
              storeName = builtins.substring 33 (builtins.stringLength storePath) (baseNameOf storePath);
              inWorkingTree =
                workingTreeString != null
                && (plain == workingTreeString || final.hasPrefix "${workingTreeString}/" plain);
              inRootCopy =
                toString root.outPath
                + builtins.substring (builtins.stringLength workingTreeString) (builtins.stringLength plain) plain;
            in
            if rootString != null && (plain == rootString || final.hasPrefix "${rootString}/" plain) then
              toString root.outPath
              + builtins.substring (builtins.stringLength rootString) (builtins.stringLength plain) plain
            else if inWorkingTree then
              if builtins.pathExists inRootCopy then
                inRootCopy
              else
                throw ''
                  caisson.nix-unit: ${what} runs nix-unit in the build sandbox, which holds only files in
                  the Nix store, and ${entry} is the file `${string}`, which is in the working
                  tree of the root, `${workingTreeString}`, but not in the root's store copy,
                  `${rootString}`. Git copies only the files it tracks. Track the file in git
                  (`git add`).
                ''
            else if final.hasPrefix "${builtins.storeDir}/" plain && builtins.length parts >= 4 then
              if builtins.isPath file then
                # Interpolating a path in the store copies it to another
                # store path. `builtins.path` over the store path under
                # its name gives that store path, with that store path as
                # its context, and adds the tree where the store does
                # not hold it yet.
                "${builtins.path {
                  path = storePathOf file;
                  name = storeName;
                }}"
                + below
              else if builtins.hasContext string then
                string
              else
                "${builtins.path {
                  path = /. + storePath;
                  name = storeName;
                }}"
                + below
            else
              throw ''
                caisson.nix-unit: ${what} runs nix-unit in the build sandbox, which holds only files in
                the Nix store, and ${entry} is the file `${string}`, outside the store.
                Evaluate the top configuration as a flake, whose files Nix copies to the store, or
                move the file into a source the top configuration pins.
              '';

          isFlakeSource = source: builtins.isAttrs source && (source._type or null) == "flake";

          # What identifies a flake on the chain of inputs that leads to
          # it: its store path and the store paths of its inputs.
          flakeKeyOf =
            source:
            let
              pathOf = value: builtins.unsafeDiscardStringContext (toString (value.outPath or value));
            in
            {
              path = pathOf source;
              inputs = builtins.mapAttrs (_: pathOf) (source.inputs or { });
            };

          # A source and every source it reaches through its inputs, as
          # the nodes of a graph keyed by an identifier: the hash of the
          # node. An input of a node is the identifier of the node of the
          # input, or `back`, the position of the input on the chain of
          # flakes that leads to the node, counted from the node itself
          # at 0. A flake whose inputs lead back to it is a cycle, which
          # a lock file holds when an input of a flake follows a flake
          # that has the first flake among its inputs. `reach` is how
          # many flakes above the node its back inputs and those of the
          # nodes below it lead to. A node of reach 0 is `closed`: the
          # flakes it reaches are the node and the nodes below it.
          graphOf =
            entry: chain: source:
            let
              isFlake = isFlakeSource source;
              outPath = inStore entry (if builtins.isAttrs source then source.outPath else source);
              # The `outPath` of the source information where it differs
              # from the `outPath` of the source: the tree a relative path
              # input lies in, or the tree whose subdirectory `dir` the
              # source is. Null where the two are the same.
              sourceInfoPath =
                let
                  path = if builtins.isAttrs source then source.sourceInfo.outPath or null else null;
                  plainOf = value: builtins.unsafeDiscardStringContext (toString value);
                in
                if path == null || plainOf path == plainOf source.outPath then null else inStore entry path;
              within = [ (flakeKeyOf source) ] ++ chain;
              edgeOf =
                name: input:
                let
                  back =
                    if isFlakeSource input then
                      final.lists.findFirstIndex (key: key == flakeKeyOf input) null within
                    else
                      null;
                in
                if back != null then
                  { inherit back; }
                else
                  { graph = graphOf "the input `${name}` of ${entry}" within input; };
              edges = if isFlake then builtins.mapAttrs edgeOf (source.inputs or { }) else { };
              graphs = builtins.concatMap (edge: if edge ? graph then [ edge.graph ] else [ ]) (
                builtins.attrValues edges
              );
              reach = builtins.foldl' final.max 0 (
                builtins.map (edge: if edge ? graph then edge.graph.reach - 1 else edge.back) (
                  builtins.attrValues edges
                )
              );
              # `builtins.toJSON` writes an attribute set that has an
              # `outPath` as that string alone, so the store path of a
              # node is its `path`.
              node = {
                path = outPath;
                flake = isFlake;
                inputs = builtins.mapAttrs (
                  _: edge: if edge ? graph then { inherit (edge.graph) id; } else { inherit (edge) back; }
                ) edges;
                info = sourceInfoOf source;
                inherit sourceInfoPath;
                closed = reach == 0;
              };
              id = builtins.hashString "sha256" (builtins.unsafeDiscardStringContext (builtins.toJSON node));
            in
            {
              inherit id reach;
              nodes = builtins.foldl' (nodes: graph: nodes // graph.nodes) { ${id} = node; } graphs;
            };

          graphsOf = kind: builtins.mapAttrs (name: graphOf "the ${kind} `${name}`" [ ]);
          idsOf = builtins.mapAttrs (_: graph: graph.id);
          nodesOf =
            graphs: builtins.foldl' (nodes: graph: nodes // graph.nodes) { } (builtins.attrValues graphs);

          libDependencies = graphsOf "dependency" (libManifest.dependencies or { });
          projects = graphsOf "project" (libManifest.projects or { });
          dependencies = graphsOf "dependency" (manifest.dependencies or libManifest.dependencies or { });

          # The entries of a registry that the library registered
          # itself, without those of its projects, which are named
          # `<project>/<name>` and come back with the projects.
          local = final.filterAttrs (name: _: !(final.hasInfix "/" name));

          fileOf =
            entry: attribute: value:
            if builtins.isAttrs value && value ? ${attribute} && value.${attribute} != null then
              inStore entry value.${attribute}
            else
              throw ''
                caisson.nix-unit: ${what} runs nix-unit in the build sandbox over the library composed
                again from its record, and ${entry} was registered as a value, with no file to
                register it from. Register it from a file, as the directory readers of
                caisson-core do.
              '';

          classEntries =
            kind: registry:
            builtins.mapAttrs (
              group: entries:
              builtins.mapAttrs (name: fileOf "the ${kind} `${kind}s.${group}.${name}`" "_file") (local entries)
            ) registry;

          # The local entries of a data directory registry, by kind and
          # name, each as `entryOf` records it.
          dataDirEntries =
            argument: entryOf: registry:
            builtins.mapAttrs (
              kind: entries: builtins.mapAttrs (name: entryOf "`${argument}.${kind}.${name}`") (local entries)
            ) registry;

          # An eval data directory is the directory itself, named as the
          # file of a registry entry is, and whether it was registered as
          # a string. A string keeps its context, which JSON does not
          # write, so the record holds the context beside it.
          evalDataDirOf =
            key: entry:
            let
              file = inStore "the eval data directory ${key}" entry;
              string = !(builtins.isPath entry);
            in
            {
              inherit file string;
              context = if string then builtins.getContext file else { };
            };

          # A source directory is a store path that a copy of a directory
          # made, as `mkSourceDir` makes it, or a directory below one,
          # such as `"${mkSourceDir ./crates}/app"` or
          # `"${dependencies.foo}/sub"`: the sandbox copies the same
          # directory to the store again under the same name, which gives
          # the same store path, and appends the path below it. The
          # record names the store path, its name, and the path of the
          # entry below it. A store path that a
          # derivation built has the store path of its derivation as its
          # context, and no copy gives it.
          sourceDirOf =
            key: entry:
            let
              string = toString entry;
              plain = builtins.unsafeDiscardStringContext string;
              storePath = builtins.concatStringsSep "/" (final.take 4 (final.splitString "/" plain));
              context = builtins.getContext string;
            in
            if builtins.isPath entry then
              {
                path = inStore "the source directory ${key}" entry;
                name = null;
                below = "";
              }
            else if builtins.attrNames context == [ storePath ] && context.${storePath} == { path = true; } then
              {
                # The store path alone, with the context of the entry.
                path = builtins.substring 0 (builtins.stringLength storePath) string;
                name = builtins.substring 33 (builtins.stringLength storePath) (baseNameOf storePath);
                below = builtins.substring (builtins.stringLength storePath) (builtins.stringLength plain) plain;
              }
            else
              throw ''
                caisson.nix-unit: ${what} runs nix-unit in the build sandbox over the library composed
                again from its record, and the source directory ${key} is `${plain}`, a store
                path that no copy of a directory gives, such as the output of a derivation.
                The sandbox registers a source directory again by copying it to the store.
                Register a directory with `lib.caisson.mkSourceDir`, as the directory
                readers of caisson-core do.
              '';

          libOverlays = final.filterAttrs (
            name: _: ((libManifest.libOverlayProjects or { }).${name} or null) == null
          ) (libManifest.libOverlays or { });

          # The registry names of the lib overlays the library applied,
          # in the order of the layers of its history.
          appliedKeys = builtins.map (event: event.key) (
            builtins.filter (event: event.type == "lib" && event.operation == "layer") (
              libManifest.history or [ ]
            )
          );
          libOverlayImports =
            let
              byKey = builtins.listToAttrs (
                builtins.map
                  (name: {
                    name = libManifest.libOverlays.${name}.key or name;
                    value = name;
                  })
                  (
                    builtins.filter (name: !(final.hasPrefix "caisson-core/" name)) (
                      builtins.attrNames (libManifest.libOverlays or { })
                    )
                  )
              );
            in
            final.unique (
              builtins.concatMap (key: if byKey ? ${key} then [ byKey.${key} ] else [ ]) appliedKeys
            );

          defaultEcosystemSrc = builtins.mapAttrs (
            ecosystem: name:
            if builtins.isString name then
              name
            else
              throw ''
                caisson.nix-unit: ${what} runs nix-unit in the build sandbox over the library composed
                again from its record, and the `defaultEcosystemSrc` of the library returns a
                ${ecosystem} source that is none of its dependencies.
              ''
          ) (libManifest.defaultEcosystemSrcNames or { });

          # The names of the `pin` of each source that has one, without
          # `dir`, which mkLib uses to relativize a pin. The sandbox
          # gives each such source a `pin` with these names, each of
          # which fails when forced, since no pin reader runs there.
          pinNamesOf = builtins.mapAttrs (
            _: source:
            if builtins.isAttrs source && source ? pin && builtins.isAttrs source.pin then
              builtins.attrNames (builtins.removeAttrs source.pin [ "dir" ])
            else
              null
          );

          # The default updaters `upgrades` declared, by dependency name:
          # each recorded dependency whose `upgrade` has a position.
          upgrades = builtins.mapAttrs (_: dependency: { inherit (dependency.upgrade) updater args; }) (
            final.filterAttrs (
              _: dependency: builtins.isAttrs dependency && (dependency.upgrade.position or null) != null
            ) (libManifest.dependencies or { })
          );
        in
        {
          callFlake = "${../framework/call-flake.nix}";
          # The caisson-core source that composed the library: the
          # source two directories above the file of a lib overlay of
          # caisson-core, `lib-overlays/<name>` of that source.
          core =
            let
              origin = libManifest.libOverlays."caisson-core/lifecycle".origin;
            in
            inStore "the caisson-core source" (dirOf (dirOf (toString origin)));
          nodes = nodesOf libDependencies // nodesOf projects // nodesOf dependencies;
          composition = {
            dependencies = idsOf libDependencies;
            projects = idsOf projects;
            # A root has fixed names, each null where the root reader has
            # no value, so the root keeps every name with a value that
            # JSON writes, null included. The root's `outPath` is written
            # as `storePath`, since JSON writes an attribute set that
            # holds `outPath` as that string alone. `path` is written as a string in the store: a
            # `path` inside the root's store path as itself, and any
            # other `path`, such as the directory in the git working
            # tree that `roots.git` gives, as the root's store path,
            # which holds the copy of that directory. A path value
            # written to JSON would be copied to the store.
            root =
              if root == null then
                null
              else
                {
                  info =
                    final.filterAttrs
                      (
                        _: value: value == null || builtins.isString value || builtins.isInt value || builtins.isBool value
                      )
                      (
                        builtins.removeAttrs root [
                          "outPath"
                          "path"
                        ]
                      );
                  storePath = toString root.outPath;
                  path =
                    let
                      path = root.path or null;
                      plain = toString path;
                    in
                    if path == null then
                      null
                    else if plain == rootString || final.hasPrefix "${rootString}/" plain then
                      plain
                    else
                      rootString;
                };
            name = libManifest.name or null;
            systems = libManifest.systems or null;
            inherit defaultEcosystemSrc libOverlayImports upgrades;
            libOverlays = builtins.mapAttrs (name: fileOf "the lib overlay `${name}`" "origin") libOverlays;
            modules = classEntries "module" (libManifest.modules or { });
            configs = classEntries "config" (libManifest.configs or { });
            pkgOverlays = builtins.mapAttrs (name: fileOf "the package overlay `${name}`" "origin") (
              local (libManifest.pkgOverlays or { })
            );
            evalDataDirs = dataDirEntries "evalDataDirs" evalDataDirOf (libManifest.evalDataDirs or { });
            sourceDirs = dataDirEntries "sourceDirs" sourceDirOf (libManifest.sourceDirs or { });
            pkgSets = builtins.attrNames (libManifest.pkgSets or { });
          };
          dependencies = idsOf dependencies;
          pins = {
            libDependencies = pinNamesOf (libManifest.dependencies or { });
            projects = pinNamesOf (libManifest.projects or { });
            dependencies = pinNamesOf (manifest.dependencies or libManifest.dependencies or { });
          };
          tests = inStore "the file of the tests" tests;
          inherit what;
        };

      evaluate =
        args:
        { lib, manifest }:
        let
          selection = lib.caisson.integrations;

          name = manifest.name or null;
          inherit (manifest) system;
          what =
            if name != null then
              "the nix-unit configuration `${name}` for ${system}"
            else
              "this nix-unit configuration for ${system}";

          pkgSets = selection.pkgSetsForSystem { inherit context what; } manifest system;
          pkgs = selection.pkgSetOf { inherit context what; } manifest pkgSets;

          registry = lib.caisson.modules.nixUnit or { };
          frameworkModules = selection.frameworkModules "nixUnit" registry;
          moduleImports = selection.moduleImportsOf "nixUnit" { inherit lib manifest; } args;

          # The configuration's module: the module passed, else the
          # configuration registered under the configuration's name
          # (`configs/nix-unit/<name>`).
          configModule = selection.configModuleOf {
            inherit lib name;
            integration = "nix-unit";
            configModule = args.configModule or null;
          };

          # The package set the configuration runs on, as the module
          # argument `pkgs`.
          pkgsModule = selection.caissonModule {
            key = "caisson.nixUnit.pkgs";
            file = "caisson-nix-unit:pkgs";
            module = {
              _file = "caisson-nix-unit:pkgs";
              _module.args = {
                inherit pkgs;
              };
            };
          };

          moduleList =
            frameworkModules
            ++ moduleImports registry
            ++ (if configModule == null then [ ] else [ configModule ])
            ++ [ pkgsModule ];

          # The module system hands every module the `lib` that
          # `evalModules` closed over unless `lib` is a special
          # argument. The composed library is passed as the special
          # argument `lib`, so the modules of the configuration receive
          # `lib.caisson`, and the `caisson` module of the `generic`
          # class uses it while the module system resolves `imports`.
          deferred = final.caisson.integrations.deferOptionCheck manifest evaluation;
          inherit (deferred) value;
          # The special arguments, and the module that refuses the
          # configuration where they name one caisson supplies.
          special = selection.ecosystemSpecialArgsOf {
            context = "caisson.nix-unit";
          } { inherit lib; } args;
          evaluation = lib.evalModules (
            {
              class = "nixUnit";
              specialArgs = special.value;
              modules = moduleList ++ special.modules;
            }
            // selection.ecosystemArgsBeside { } args
          );
          inherit (value) config;

          derivationName = if name != null then "nix-unit-${name}" else "nix-unit";

          data = pkgs.writeText "${derivationName}.json" (
            builtins.toJSON (sandboxDataOf {
              inherit lib manifest what;
              inherit (config) tests;
            })
          );

          # The file nix-unit evaluates: the suite of the tests, called with
          # the library composed again in the sandbox.
          expression = pkgs.writeText "${derivationName}.nix" ''
            import ${./sandbox.nix} { data = ${data}; }
          '';

          # The projects of the library that are values with no source
          # tree, which the sandbox cannot evaluate again. They are
          # refused before the check is instantiated.
          projectsWithoutSource = builtins.filter (
            name:
            let
              project = lib.caisson-core.libManifest.projects.${name};
            in
            builtins.isAttrs project && !(project ? outPath)
          ) (builtins.attrNames (lib.caisson-core.libManifest.projects or { }));

          # nix-unit opens a Nix store, and the build sandbox has no
          # daemon to connect to. `NIX_REMOTE` names a local store
          # under the build directory whose store directory is
          # ${builtins.storeDir}, so the store paths the expression names
          # are the paths the sandbox holds, as in nix-unit's flake-parts
          # module.
          run =
            if projectsWithoutSource != [ ] then
              throw ''
                caisson.nix-unit: ${what} runs nix-unit in the build sandbox over the library composed
                again from its record. The project `${builtins.head projectsWithoutSource}` is a value with
                no `outPath`, not a source tree. The top configuration that `import dependencies.<name>`
                returns is such a value. The sandbox evaluates each project again from its
                source tree, as a flake or as the tree itself. It cannot evaluate a top
                configuration that fetches the sources it pins. Select the project from the dependencies
                of a flake pin reader (`pins.flake` or `pins.flake-compat`), which hands over
                the flake with its source tree.
              ''
            else
              pkgs.runCommand derivationName
                {
                  nativeBuildInputs = [ config.package ];
                }
                ''
                  export HOME="$(realpath .)"
                  unset NIX_STORE
                  export NIX_STORE_DIR=${builtins.storeDir}
                  export NIX_REMOTE="$HOME/storedata"
                  nix-unit --show-trace --extra-experimental-features "flakes pipe-operators" ${expression}
                  touch $out
                '';
        in
        {
          inherit (deferred)
            value
            config
            options
            graph
            confirm
            ;
          # What evalModules received, element by element.
          modules = moduleList;
          outputs = {
            inherit (config) tests package;
            inherit expression run;
          };
        };

      configuration =
        args:
        final.caisson.integrations.mkModuleConfiguration {
          selection = {
            class = "nixUnit";
            inherit args;
          };
          type = "nix-unit";
          # A nix-unit configuration is evaluated per system: it has an
          # evaluation result for each system its parent evaluates its
          # children for.
          perSystem = true;
          defaultPkgs = args.defaultPkgs or null;
          # A nix-unit configuration is published in no output
          # attribute set: it leaves the flake as its check alone.
          exportsTo = null;
          checks =
            { outputs, ... }:
            {
              unit = {
                derivation = outputs.run;
                category = "unit";
                description = "nix-unit runs the test cases of the file in `tests`, and every case passes";
              };
            };
          evaluate = evaluate args;
        };

      integration = final.caisson.integrations.mkIntegration {
        name = "nix-unit";
        class = "nixUnit";
        # A nix-unit configuration is always the child of another
        # configuration, whose library its tests receive, so it has no
        # `mkTopConfiguration`.
        /**
          Builds a nix-unit configuration, a configuration of the
          `nixUnit` class whose tests receive the library that the
          parent configuration receives.

          The result is a configuration, called with `{ name, parent }`.
          The configuration that declares it under
          `caisson.children.nix-unit.<name>` finalizes it. The
          integration resolves no ecosystem source.

          # Inputs

          Takes an attribute set with these attributes:

          `configModule` (Null | Module; default `null`)

          : The configuration's module. When null, the configuration
            registered under its name in `configs/nix-unit`. A
            configuration with nothing registered under its name is
            refused. A top configuration whose `mkLib` call passes no `name` is
            not refused when nothing is registered for the integration,
            and has no config module. Pass `configModule = { };` for
            none.

          `defaultPkgs` (Null | (AttrSet -> AttrSet); default `null`)

          : The package set selection for the configuration: a function
            that receives the package sets available where the
            configuration is declared, by package config name, each for
            the system the configuration is evaluated for, and returns
            the set. Its `nix-unit` is the default of the `package`
            option, the program that runs the tests, and its
            `runCommand` builds the check. When null, the selection of
            the nearest configuration above applies, and the package
            set named `default` where none above selects.

          `moduleImports` (Null | (Lib -> [Module]); default `null`)

          : The selection from `lib.caisson.modules.nixUnit`, as a
            function of the library that the configuration is evaluated
            with. It replaces the default selection, which is every
            entry named `default` followed by what the configurations
            above add.

          `extraModuleImports` (Null | (Lib -> [Module]); default `null`)

          : Modules added to the selection, whichever it is.

          `excludedDefaultModuleImports` (Null | (Lib -> [Module]); default `null`)

          : Registered modules removed from the default selection,
            matched by registry key, such as
            `lib: [ lib.caisson.modules.nixUnit.<name> ]`. A module
            missing from the default selection is not an error. It
            removes nothing from `moduleImports`.

          `tags` (Null | [String]; default `null`)

          : The configuration's tags, in place of its default tags.

          `extraTags` (Null | [String]; default `null`)

          : Tags added to the tags, whichever apply.

          `excludedDefaultTags` (Null | [String]; default `null`)

          : Tags removed from the default tags. It removes nothing
            from `tags`.

          # Type

          ```
          mkConfiguration ::
            {
              configModule? :: Null | Module;
              defaultPkgs? :: Null | (AttrSet -> AttrSet);
              moduleImports? :: Null | (Lib -> [Module]);
              extraModuleImports? :: Null | (Lib -> [Module]);
              excludedDefaultModuleImports? :: Null | (Lib -> [Module]);
              tags? :: Null | [String];
              extraTags? :: Null | [String];
              excludedDefaultTags? :: Null | [String];
            }
            -> Configuration
          ```
        */
        mkConfiguration =
          {
            # The configuration's module. When absent, the configuration
            # registered under the configuration's name
            # (`lib.caisson.configs.nix-unit.<name>`). A configuration
            # with nothing registered under its name is refused. A
            # top configuration whose `mkLib` call passes no `name` is not
            # refused when nothing is registered for the integration,
            # and has no config module. Pass `configModule = { };` for
            # none. Further
            # modules of the class are selected with `moduleImports`,
            # from the registry.
            configModule ? null,
            # The package set the configuration runs on, whose `nix-unit`
            # runs the tests and whose `runCommand` builds the check: a
            # function that receives the package sets available where
            # the configuration is declared, by package config name,
            # each for the system the configuration is evaluated for,
            # and returns the set. When absent, the selection of the
            # nearest configuration above, and the set named `default`
            # where none above selects.
            defaultPkgs ? null,
            # The selection over the nixUnit class of the registry. It
            # replaces the default of the class, which is every entry
            # named `default` followed by what the configurations
            # above added.
            moduleImports ? null,
            # A selection added to that selection, whichever it is.
            extraModuleImports ? null,
            # Registered modules removed from the default selection of
            # the nixUnit class, matched by registry key: a function of
            # the configuration's lib,
            # `lib: [ lib.caisson.modules.nixUnit.<name> ]`. Naming a
            # module the default does not hold is not an error. It does
            # not remove a module beside `moduleImports`.
            excludedDefaultModuleImports ? null,
            # The tags of the configuration, a list of strings, in place
            # of its default tags.
            tags ? null,
            # Tags added to the tags, whichever apply.
            extraTags ? null,
            # Tags removed from the default tags. It does not remove a tag beside
            # `tags`.
            excludedDefaultTags ? null,
          }@args:
          configuration args;
        /**
          [`mkConfiguration`](lib.md#lib.caisson.nix-unit.mkConfiguration)
          with `ecosystemArgs`, the arguments merged over the
          `evalModules` call last. Its `specialArgs` join the special
          argument that caisson supplies, `lib`, and may not use the
          name `lib`.

          # Inputs

          Takes an attribute set with the attributes of
          `mkConfiguration`, and `ecosystemArgs`:

          `configModule` (Null | Module; default `null`)

          : As for `mkConfiguration`.

          `defaultPkgs` (Null | (AttrSet -> AttrSet); default `null`)

          : As for `mkConfiguration`.

          `moduleImports` (Null | (Lib -> [Module]); default `null`)

          : As for `mkConfiguration`.

          `extraModuleImports` (Null | (Lib -> [Module]); default `null`)

          : As for `mkConfiguration`.

          `excludedDefaultModuleImports` (Null | (Lib -> [Module]); default `null`)

          : As for `mkConfiguration`.

          `tags` (Null | [String]; default `null`)

          : As for `mkConfiguration`.

          `extraTags` (Null | [String]; default `null`)

          : As for `mkConfiguration`.

          `excludedDefaultTags` (Null | [String]; default `null`)

          : As for `mkConfiguration`.

          `ecosystemArgs` (Null | AttrSet; default `null`)

          : The arguments of the `evalModules` call, merged over the
            call that caisson composes.

          # Type

          ```
          mkConfigurationWithEcosystemArgs ::
            {
              configModule? :: Null | Module;
              defaultPkgs? :: Null | (AttrSet -> AttrSet);
              moduleImports? :: Null | (Lib -> [Module]);
              extraModuleImports? :: Null | (Lib -> [Module]);
              excludedDefaultModuleImports? :: Null | (Lib -> [Module]);
              tags? :: Null | [String];
              extraTags? :: Null | [String];
              excludedDefaultTags? :: Null | [String];
              ecosystemArgs? :: Null | AttrSet;
            }
            -> Configuration
          ```
        */
        mkConfigurationWithEcosystemArgs =
          {
            configModule ? null,
            defaultPkgs ? null,
            moduleImports ? null,
            extraModuleImports ? null,
            excludedDefaultModuleImports ? null,
            tags ? null,
            extraTags ? null,
            excludedDefaultTags ? null,
            ecosystemArgs ? null,
          }@args:
          configuration args;
      };
    in
    {
      caisson = (prev.caisson or { }) // {
        nix-unit =
          let
            prevNs = (prev.caisson or { }).nix-unit or { };
          in
          prevNs
          // integration.namespace
          // {
            types = (prevNs.types or { }) // integration.namespace.types;
          };
      };
    };

}
