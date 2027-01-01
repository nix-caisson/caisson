# SPDX-License-Identifier: MIT
#
# The check `registries`, and the entries of the registries it forces.
{
  final,
  closure-lib,
  h,
}:
let
  inherit (h)
    checkNodesOf
    frameworkModules
    inSource
    positionOf
    readerKeyOf
    registryEntriesAlone
    registryEntriesOf
    registryPartsOf
    showNamePath
    ;
  inherit (final.caisson-core.lists)
    unique
    last
    ;
  inherit (final.caisson-core.attrsets) genAttrs;
  inherit (final.caisson-core.strings) hasInfix;
  inherit (final.caisson-core.functions) functionArgs;
in
{
  # The registry entries a module evaluation evaluated, with the
  # options under `caisson` that each entry defines.
  #
  # A registry entry that defines an option under `caisson`, such as
  # `caisson.forChildren.systems`, depends on the module that
  # declares the option. Most of these options are declared by the
  # framework module of the class, `closure-lib.caisson.modules.<class>.core`.
  # caisson imports the framework module into every evaluation it
  # makes, so a missing import changes nothing there. A consumer
  # who evaluates the entry outside caisson, with
  # `nixpkgs.lib.nixosSystem` over the `modules.nixos` output of a
  # flake, gets no framework module, and the definition fails as a
  # definition of an option that no module declares. An entry
  # declares that dependence by importing the module that declares
  # the option.
  #
  # `graph` is the import graph `lib.evalModules` returns: for each
  # module, its `key`, its `file`, whether it is `disabled`, and the
  # modules it imports. `options` are the options of the evaluation,
  # and `lib` its library.
  # A registry entry is a module whose key is
  # `modules.<class>.<name>@<project>` (`keyedModules`). The files
  # of an entry are the files that the modules the entry imports,
  # at any depth, name, where a module stands for every module of
  # the graph with its key. The result holds each entry by its key
  # in the registry of `lib` (`readerKeyOf`), with `project`,
  # `file`, and `defines`: for each option
  # under `caisson` that a file of the entry defines, the option
  # as `option`, the files of the entry that define it as `files`,
  # the files that declare it as `declarations`, and `declared`,
  # true when a file of the entry declares it. A
  # module that occurs under several paths of the graph is taken from
  # its first occurrence.
  registryEntriesOf =
    {
      graph,
      options,
      lib,
    }:
    let
      readerKey = readerKeyOf lib;
      isOption = value: builtins.isAttrs value && (value._type or null) == "option";
      optionsUnder =
        value:
        if isOption value then
          [ value ]
        else if builtins.isAttrs value then
          builtins.concatMap optionsUnder (builtins.attrValues value)
        else
          [ ];
      caissonOptions = optionsUnder (options.caisson or { });
      enabled = builtins.filter (node: !(node.disabled or false));
      # The modules that a module imports, at any depth, that name
      # their file, each as `file` and `wraps`. The module system
      # gives a module that names no file the file of the module
      # that imports it. A module therefore names its file when its
      # file differs from the file of the module that imports it.
      # `wraps` is true when the module imports a single module and
      # that module names its file, as the module that
      # `lib.types.deferredModule` makes of each definition does.
      namedBelow =
        node:
        builtins.concatMap (
          imported:
          let
            importedByIt = enabled imported.imports;
          in
          (
            if imported.file != node.file then
              [
                {
                  inherit (imported) file;
                  wraps = builtins.length importedByIt == 1 && (builtins.head importedByIt).file != imported.file;
                }
              ]
            else
              [ ]
          )
          ++ namedBelow imported
        ) (enabled node.imports);
      # Every module of the graph, depth first, as `node`, with the
      # file of the module that imports it as `importer`, null for
      # a module that `lib.evalModules` was given.
      occurrencesIn =
        importer: nodes:
        builtins.concatMap (
          node: [ { inherit node importer; } ] ++ occurrencesIn node.file (enabled node.imports)
        ) (enabled nodes);
      occurrences = occurrencesIn null graph;
      # The key of a module as an attribute name. The key of a
      # module imported from a file is the path of the file, a string
      # that refers to a store path, and an attribute name may not
      # refer to one.
      keyOf = node: builtins.unsafeDiscardStringContext (toString node.key);
      # The modules of the graph by key, each with `files`, the
      # files that the modules of the key name, and `imports`, the
      # keys of the modules they import, over every place the graph
      # holds a module of the key.
      #
      # The module system evaluates the modules that share a key
      # once, at the first place it reaches one of them, and the
      # graph holds each of them where it is imported. The copies
      # of a project in different store paths give a module the
      # same key and different files: a flake that pins a revision
      # of caisson and lists a project that pins another revision
      # imports the core module of caisson from each copy. The
      # declarations of the options of the
      # core module are then in the files of the copy the module
      # system reached first. A module that imports the other copy
      # imports those declarations through the key they share.
      byKey = builtins.mapAttrs (_: found: {
        files = unique (
          builtins.concatMap (
            occurrence: if occurrence.node.file != occurrence.importer then [ occurrence.node.file ] else [ ]
          ) found
        );
        imports = unique (
          builtins.concatMap (occurrence: builtins.map keyOf (enabled occurrence.node.imports)) found
        );
      }) (builtins.groupBy (occurrence: keyOf occurrence.node) occurrences);
      entries = builtins.filter (node: builtins.substring 0 8 (toString (node.key or "")) == "modules.") (
        builtins.map (occurrence: occurrence.node) occurrences
      );
      entryOf =
        node:
        let
          # The registry wraps the module of an entry in modules
          # that name no file, and the module system gives each
          # wrapper the file of the module that imports the entry.
          # When a configuration module imports the entry, the
          # wrappers carry the file of that configuration module,
          # and the definitions that the configuration module makes
          # carry the same file. The files of the entry are therefore
          # the files that the modules below the entry name, and a
          # definition belongs to the entry only when one of these
          # files makes it. The modules below the entry are those of
          # the keys the entry reaches through the imports of each
          # key (`byKey`). The file shown for the entry is the first
          # file named below the entry (`namedBelow`) whose module
          # does more than wrap a single module that names its file.
          reached = builtins.genericClosure {
            startSet = [ { key = keyOf node; } ];
            operator = found: builtins.map (key: { inherit key; }) byKey.${found.key}.imports;
          };
          named = namedBelow node;
          shown = builtins.filter (module: !module.wraps) named;
          file =
            if shown != [ ] then
              (builtins.head shown).file
            else if named != [ ] then
              (builtins.head named).file
            else
              node.file;
          # The files of the entry as attribute names.
          files = builtins.listToAttrs (
            builtins.concatMap (
              found:
              builtins.map (file: {
                name = builtins.unsafeDiscardStringContext (toString file);
                value = true;
              }) byKey.${found.key}.files
            ) reached
          );
          inEntry = file: files ? ${builtins.unsafeDiscardStringContext (toString file)};
          defined = builtins.filter (option: builtins.any inEntry option.files) caissonOptions;
          registered = registryPartsOf node.key;
        in
        {
          name = readerKey node;
          value = {
            inherit (registered) project;
            file = inSource file;
            defines = builtins.map (option: {
              option = builtins.concatStringsSep "." option.loc;
              files = builtins.map inSource (builtins.filter inEntry option.files);
              declarations = builtins.map inSource option.declarations;
              declared = builtins.any inEntry option.declarations;
            }) defined;
          };
        };
    in
    builtins.listToAttrs (builtins.map entryOf entries);

  # The registry entries of the module classes that the library
  # registers itself, each evaluated alone, by key in the registry
  # of the library (`modules.<class>.<name>`). The check
  # `registries` checks the entries that no evaluation result
  # gathered in the top configuration evaluated (`registriesCheckOf`).
  #
  # The evaluation of an entry holds the entry, the modules it
  # imports, and a module that receives every definition no option
  # declares, as the value of `_module.freeformType`. A definition
  # under `caisson` that the module receives is a definition that
  # no module the entry imports declares. The special arguments of
  # the evaluation are the library as `lib` and each name that a
  # module of the evaluation takes (`specialArgsOf`), as a value
  # that throws when it is forced. Without nixpkgs'
  # library the library evaluates no module, and the result is
  # empty.
  #
  # Each entry is `{ class, project, file, undeclared }`, with the
  # project and file of the entry as `registryEntriesOf` records
  # them, and in `undeclared`, for each option under `caisson` that
  # the entry defines and imports no declaration of, the option as
  # `option`, the files of the entry that define it as `files`, and
  # as `declarations` the files that declare it in the framework
  # module of the class (`frameworkModules`), empty where that
  # module declares nothing for the option. A definition is walked
  # along the options the framework module declares, down to the
  # first option or to the first name the framework module
  # declares nothing under, so the value of an option is never
  # forced. An entry is null where its evaluation throws, such as an
  # entry that imports a module through `modulesPath`, or that
  # needs an ecosystem source the library resolves none for.
  registryEntriesAlone =
    let
      registry = final.caisson.modules or { };
      # The arguments the module system gives every module itself.
      moduleSystemArgs = [
        "config"
        "options"
        "lib"
        "specialArgs"
        "_class"
        "_prefix"
      ];
      throwing =
        name:
        throw "caisson: the check `registries` evaluates a registry entry alone, with no special argument `${name}`.";
      isCallable = value: builtins.isFunction value || (builtins.isAttrs value && value ? __functor);
      # A module as the module system loads it: a path or a string
      # is the file it names, imported.
      loaded =
        module: if builtins.isPath module || builtins.isString module then import module else module;
      # The arguments a module takes, as `builtins.functionArgs`
      # gives them, beyond those the module system gives.
      askedBy =
        module:
        if isCallable module then
          builtins.filter (name: !builtins.elem name moduleSystemArgs) (
            builtins.attrNames (functionArgs module)
          )
        else
          [ ];
      # The modules a module imports, found by calling it with every
      # argument it takes and `config` and `options` as values that throw, and
      # with the library as `lib`.
      importsOf =
        module:
        let
          applied =
            if isCallable module then
              module (
                genAttrs (askedBy module) throwing
                // {
                  lib = final;
                  config = throwing "config";
                  options = throwing "options";
                }
              )
            else
              module;
        in
        if builtins.isAttrs applied then applied.imports or [ ] else [ ];
      # The special arguments of an evaluation of `modules`: the
      # library as `lib`, and each name that a module of `modules`
      # or a module it imports at any depth takes, beyond those
      # the module system gives, as a value that throws when it is
      # forced. The module system takes an argument the special arguments
      # hold from them, and any other argument from `config`, which
      # recurs while the module system collects the imports. An
      # evaluator passes some names as special arguments, such as
      # `modulesPath` or `osClass`, and a configuration may pass
      # more through `ecosystemArgs`, so the names are taken from the
      # modules. A module whose imports throw when it is called this way
      # contributes the arguments it takes and no import, and its
      # evaluation throws too. A file is imported once, so a cycle of
      # imports ends.
      specialArgsOf =
        modules:
        let
          itemsOf =
            position: imported:
            builtins.genList (
              index:
              let
                module = builtins.elemAt imported index;
              in
              {
                key =
                  if builtins.isPath module || builtins.isString module then
                    "file:${builtins.unsafeDiscardStringContext (toString module)}"
                  else
                    "${position}/${toString index}";
                inherit module;
              }
            ) (builtins.length imported);
          closure = builtins.genericClosure {
            startSet = itemsOf "" modules;
            operator =
              item:
              let
                tried = builtins.tryEval (
                  let
                    imported = importsOf (loaded item.module);
                  in
                  builtins.seq (builtins.length imported) imported
                );
              in
              if tried.success then itemsOf item.key tried.value else [ ];
          };
          names = unique (
            builtins.concatMap (
              item:
              let
                tried = builtins.tryEval (askedBy (loaded item.module));
              in
              if tried.success then tried.value else [ ]
            ) closure
          );
        in
        genAttrs names throwing // { lib = final; };
      receiver = {
        _file = "caisson:registries";
        config._module.freeformType = final.mkOptionType {
          name = "undeclared";
          description = "the definitions that no option declares";
          merge = _loc: definitions: { "caisson undeclared" = definitions; };
        };
      };
      evaluate =
        modules:
        final.evalModules {
          specialArgs = specialArgsOf modules;
          modules = modules ++ [ receiver ];
        };
      # The options under `caisson` that the framework module of
      # each class declares.
      frameworkOptions = builtins.mapAttrs (
        class: entries: (evaluate (frameworkModules class entries)).options.caisson or { }
      ) registry;
      isOption = value: builtins.isAttrs value && (value._type or null) == "option";
      # The values a definition holds below the properties
      # `mkIf`, `mkMerge`, `mkOverride`, `mkOrder` and
      # `mkDefinition`. No condition of `mkIf` is forced.
      contentsOf =
        value:
        let
          type = if builtins.isAttrs value then value._type or null else null;
        in
        if type == "if" || type == "override" || type == "order" then
          contentsOf value.content
        else if type == "merge" then
          builtins.concatMap contentsOf value.contents
        else if type == "definition" then
          contentsOf value.value
        else
          [ value ];
      # The options a definition of `loc` defines, found along
      # `options`, each `{ loc, declarations }`.
      definedAlong =
        options: loc: value:
        if isOption options then
          [
            {
              inherit loc;
              inherit (options) declarations;
            }
          ]
        else
          builtins.concatMap (
            content:
            if options != null && builtins.isAttrs content && !(content ? _type) then
              builtins.concatMap (
                name: definedAlong (options.${name} or null) (loc ++ [ name ]) content.${name}
              ) (builtins.attrNames content)
            else
              [
                {
                  inherit loc;
                  declarations = [ ];
                }
              ]
          ) (contentsOf value);
      aloneOf =
        class: name:
        let
          key = "modules.${class}.${name}";
          evaluated = evaluate [ registry.${class}.${name} ];
          received = builtins.filter (
            definition: builtins.isAttrs definition.value && definition.value ? caisson
          ) (evaluated.config."caisson undeclared" or [ ]);
          defined = builtins.concatMap (
            definition:
            builtins.map (found: found // { inherit (definition) file; }) (
              definedAlong frameworkOptions.${class} [ "caisson" ] definition.value.caisson
            )
          ) received;
          byOption = builtins.groupBy (found: builtins.concatStringsSep "." found.loc) defined;
          recorded =
            (registryEntriesOf {
              inherit (evaluated) graph options;
              lib = final;
            }).${key} or {
              project = null;
              file = key;
            };
          result = {
            inherit class;
            inherit (recorded) project file;
            undeclared = builtins.map (option: {
              inherit option;
              files = unique (builtins.map (found: inSource found.file) byOption.${option});
              declarations = unique (builtins.map inSource (builtins.head byOption.${option}).declarations);
            }) (builtins.attrNames byOption);
          };
          tried = builtins.tryEval (builtins.deepSeq result result);
        in
        {
          name = key;
          value = if tried.success then tried.value else null;
        };
    in
    if final ? evalModules then
      builtins.listToAttrs (
        builtins.concatMap (
          class:
          builtins.map (aloneOf class) (
            builtins.filter (name: !hasInfix "/" name) (builtins.attrNames registry.${class})
          )
        ) (builtins.attrNames registry)
      )
    else
      { };

  # The check `registries` of a top configuration for `system`, by name,
  # the default check every top configuration carries.
  #
  # It checks that every entry of the registries of the library can
  # be forced. A directory reader (`mkModules`, `mkLibOverlays`,
  # `mkPkgOverlays`, `mkEvalDataDirs`, `mkSourceDirs`) lists every
  # entry of the directory it reads, and an entry that is not what
  # the directory holds throws when it is forced, and so does an entry
  # of a group of `configs` that names no integration. Nothing else
  # forces every entry of `configs`, so without this check a stray
  # file there, or a group under the wrong name, would vanish from
  # the registry unreported. A module of a class that the library
  # registers itself whose file throws when it is imported cannot be
  # forced either (`loadedModule`).
  #
  # It checks that every registry entry that defines an option under
  # `caisson` imports a module that declares that option. It takes
  # the entries that the evaluation results gathered in the
  # top configuration evaluated (`registryEntriesOf`, `checkNodesOf`), each
  # evaluation result that is for `system` or for no system, as
  # those results evaluated them. It evaluates alone each entry of the module
  # classes that the library registers itself which none of those
  # results evaluated (`registryEntriesAlone`). It skips such an entry when its
  # evaluation alone throws. Its
  # category is `eval`: the derivation builds nothing, and its
  # build fails, printing the entries and the options, when any
  # entry defines an option that it imports no declaration of. The
  # derivation runs `/bin/sh`, so it needs no package set.
  registriesCheckOf =
    { manifest, system }:
    let
      nodes = builtins.filter (
        node:
        let
          nodeSystem =
            let
              above = builtins.filter (ancestor: ancestor ? system) (node.manifest.ancestors or [ ]);
            in
            if node.manifest ? system then
              node.manifest.system
            else if above == [ ] then
              null
            else
              (last above).system;
        in
        nodeSystem == null || nodeSystem == system
      ) (checkNodesOf manifest);
      missing = builtins.concatMap (
        node:
        let
          entries = node.manifest.registryEntries or null;
        in
        if entries == null then
          [ ]
        else
          builtins.concatMap (
            key:
            let
              entry = entries.${key};
              undeclared = builtins.filter (definition: !definition.declared) entry.defines;
            in
            if undeclared == [ ] then
              [ ]
            else
              [
                {
                  inherit key entry undeclared;
                  where = "evaluated in ${showNamePath node.namePath}";
                }
              ]
          ) (builtins.attrNames entries)
      ) nodes;
      # The entries those evaluation results evaluated, as attribute
      # names.
      evaluatedKeys = builtins.listToAttrs (
        builtins.concatMap (
          node:
          builtins.map (key: {
            name = key;
            value = true;
          }) (builtins.attrNames (node.manifest.registryEntries or { }))
        ) nodes
      );
      missingAlone = builtins.concatMap (
        key:
        let
          entry = registryEntriesAlone.${key};
        in
        if evaluatedKeys ? ${key} || entry == null || entry.undeclared == [ ] then
          [ ]
        else
          [
            {
              inherit key entry;
              inherit (entry) undeclared;
              where = "evaluated alone";
            }
          ]
      ) (builtins.attrNames registryEntriesAlone);
      # Each entry is reported for the first evaluation result that
      # evaluated it.
      firstOf = builtins.foldl' (
        seen: found: if seen ? ${found.key} then seen else seen // { ${found.key} = found; }
      ) { } (missing ++ missingAlone);
      showFound =
        found:
        let
          project = if found.entry.project == null then "" else " of the project `${found.entry.project}`";
        in
        ''
          `${found.key}`${project}, file ${found.entry.file}, ${found.where}:
          ${builtins.concatStringsSep "\n" (
            builtins.map (
              definition:
              "  defines `${definition.option}` in ${builtins.concatStringsSep ", " definition.files}, ${
                  if definition.declarations == [ ] then
                    "which no module caisson imports declares"
                  else
                    "declared in ${builtins.concatStringsSep ", " definition.declarations}"
                }"
            ) found.undeclared
          )}'';
      undeclaredMessage = ''
        caisson: these registry entries define options under `caisson` and import no
        module that declares them:

        ${builtins.concatStringsSep "\n" (builtins.map showFound (builtins.attrValues firstOf))}

        caisson imports the framework module of the class into every evaluation it
        makes, so the definitions work inside caisson. A configuration evaluated outside
        caisson, such as a NixOS configuration built with `nixpkgs.lib.nixosSystem` from
        the `modules.nixos` output of this flake, does not import it, and each of these
        definitions fails there as a definition of an undeclared option. Import the
        module that declares each option into the entry. Most of these options are
        declared by the core module of caisson for the class, the registry entry
        `core` of the class, which a flake that lists caisson in `projects` has as
        `closure-lib.caisson.modules.<class>."caisson/core"`.
      '';
      # The library's registry entries that throw when they are forced.
      # Each is a record of `name`, the entry as
      # `<registry>.<class>.<name>` or `<registry>.<name>`, a name
      # quoted where Nix would quote it, and `attribute`, the library
      # attribute under `root` that gives the entry's error.
      registered = final.caisson-core.libManifest or { };
      manifestRoot = "lib.caisson.libManifest";
      libRoot = "lib.caisson";
      showName =
        name: if builtins.match "[a-zA-Z_][a-zA-Z0-9_'-]*" name != null then name else builtins.toJSON name;
      unreadableEntry = root: name: {
        inherit name;
        attribute = "${root}.${name}";
      };
      unreadableIn =
        root: prefix: entries:
        builtins.map (name: unreadableEntry root "${prefix}.${showName name}") (
          builtins.filter (name: !(builtins.tryEval (builtins.seq entries.${name} true)).success) (
            builtins.attrNames entries
          )
        );
      unreadableByClass =
        root: prefix: registry:
        builtins.concatMap (class: unreadableIn root "${prefix}.${showName class}" registry.${class}) (
          builtins.attrNames registry
        );
      # The number of modules `module` loads before any of them is
      # given its arguments: the module, and each module that a
      # loaded module that is an attribute set imports. A path or a
      # string is the file it names, imported. A file is imported once,
      # so a cycle of imports ends. A module entry that `mkModule`
      # makes from a file imports that file, so counting the modules
      # of the entry throws when its file throws when it is
      # imported. A module that is a function is not called, so a
      # function whose body throws does not throw here.
      loadedModule =
        module:
        let
          load = module: if builtins.isPath module || builtins.isString module then import module else module;
          itemsOf =
            position: imported:
            builtins.genList (
              index:
              let
                module = builtins.elemAt imported index;
              in
              {
                key =
                  if builtins.isPath module || builtins.isString module then
                    "file:${builtins.unsafeDiscardStringContext (toString module)}"
                  else
                    "${position}/${toString index}";
                inherit module;
              }
            ) (builtins.length imported);
        in
        builtins.length (
          builtins.genericClosure {
            startSet = itemsOf "" [ module ];
            operator =
              item:
              let
                loaded = load item.module;
                imports = if builtins.isAttrs loaded then loaded.imports or [ ] else [ ];
              in
              if builtins.isList imports then itemsOf item.key imports else [ ];
          }
        );
      # The entries of the module classes the library registers
      # itself (`registryEntriesAlone`) whose files throw when they
      # are imported.
      unimportable =
        let
          registry = final.caisson.modules or { };
        in
        builtins.concatMap (
          class:
          builtins.map (name: unreadableEntry libRoot "modules.${showName class}.${showName name}") (
            builtins.filter (
              name: !hasInfix "/" name && !(builtins.tryEval (loadedModule registry.${class}.${name})).success
            ) (builtins.attrNames registry.${class})
          )
        ) (builtins.attrNames registry);
      # The registry of configurations is checked twice: as the manifest
      # holds it, where an entry a directory reader refused throws,
      # and as the library holds it, where an entry of a group that
      # names no integration throws. An entry is listed once, under the
      # first of those that throws.
      unreadable =
        (builtins.foldl'
          (
            listed: entry:
            if listed.names ? ${entry.name} then
              listed
            else
              {
                names = listed.names // {
                  ${entry.name} = true;
                };
                entries = listed.entries ++ [ entry ];
              }
          )
          {
            names = { };
            entries = [ ];
          }
          (
            builtins.concatMap
              (registry: unreadableByClass manifestRoot registry (registered.${registry} or { }))
              [
                "modules"
                "configs"
                "evalDataDirs"
                "sourceDirs"
              ]
            ++ unreadableByClass libRoot "configs" (final.caisson.configs or { })
            ++
              builtins.concatMap (registry: unreadableIn manifestRoot registry (registered.${registry} or { }))
                [
                  "libOverlays"
                  "pkgOverlays"
                ]
            ++ unimportable
          )
        ).entries;
      unreadableMessage = ''
        caisson: these registry entries throw when they are forced or imported. Evaluate
        each library attribute below to see its error:

        ${builtins.concatStringsSep "\n" (builtins.map (entry: "  ${entry.attribute}") unreadable)}

        Each entry of a directory that `mkModules`, `mkLibOverlays` or `mkPkgOverlays`
        reads is a directory that holds a default.nix, or a symlink to such a directory.
        Each entry of a directory of a kind that `mkEvalDataDirs` or `mkSourceDirs`
        reads is a directory, or a symlink to a directory. Any other entry of the
        directory throws when it is forced. Each group of `configs` names an integration,
        and an entry of a group that names none throws when it is forced. A lib overlay
        or pkg overlay whose file throws when it is imported throws when it is forced. A
        module whose file throws when it is imported is listed as well. Forcing its
        entry does not throw, and evaluating its attribute shows the error in its
        `imports`. The error names the file or the group, or is the error of the file.
        Move each entry where its error says, fix its file, or register the entries by
        hand.
      '';
      # Finding the undeclared definitions forces the entries, so it
      # waits until every entry can be forced.
      passes = unreadable == [ ] && firstOf == { };
      message =
        if unreadable != [ ] then
          unreadableMessage
        else if firstOf == { } then
          ""
        else
          undeclaredMessage;
      position = positionOf (builtins.unsafeGetAttrPos "registries" declared);
      declared = {
        registries = {
          derivation = builtins.derivation {
            name = "registries";
            inherit system;
            builder = "/bin/sh";
            args = [
              "-c"
              (if passes then "echo pass > $out" else "printf '%s\\n' \"$message\" >&2; exit 1")
            ];
            message = if passes then "" else message;
          };
          category = "eval";
          description = "every registry entry can be evaluated, and every registry entry that defines an option under `caisson` imports a module that declares it";
          # The position of the attribute `registries` in this file.
          code = if position == null then [ ] else [ position ];
        };
      };
    in
    declared;
}
