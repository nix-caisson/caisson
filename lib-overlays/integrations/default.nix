# SPDX-License-Identifier: MIT
#
# What an integration is written from: the functions every integration
# overlay shares, under `lib.caisson.integrations`. Each integration
# imports this overlay by key, so composing any of them composes
# this, and reads the functions through `final`. `mkIntegration` and
# `mkAltIntegration` generate an integration from its declaration
# (design section 8) out of these pieces.
#
#   mkEvaluation         the evaluation an entry point performs: every
#                        integration takes exactly the caisson-shaped
#                        arguments (configModule, moduleImports,
#                        extraModuleImports, defaultPkgs, ecosystemSrc,
#                        and the few of its ecosystem) and composes the evaluator's
#                        call from them. Nothing else is forwarded: an
#                        evaluator argument handed in directly would be
#                        silently overwritten, silently dropped, or
#                        surface as a conflict deep inside the
#                        evaluator. The `...WithEcosystemArgs` variant of
#                        each entry point is the way to the evaluator's
#                        full surface: the same arguments plus
#                        `ecosystemArgs`, merged over the composed call
#                        verbatim, last. Its special arguments are the
#                        one exception (`ecosystemSpecialArgsOf`): they
#                        join those caisson supplies, and a name caisson
#                        supplies is refused.
#
#                        The signature is the pattern of the entry
#                        point. An entry point is a function of an
#                        attribute set pattern with no `...`, so Nix
#                        matches the call against the pattern before any
#                        of the body exists: a missing or unexpected
#                        argument is Nix's error, named after the
#                        entry point and raised at the call site, with
#                        no frame of the composition or the evaluator
#                        above it. The pattern names every argument the
#                        entry point takes and marks the optional arguments
#                        with `? null`; the composition supplies the
#                        value of an omitted argument, so the pattern
#                        binds `@args` and hands the call on as it came.
#                        `builtins.functionArgs` reads the signature
#                        back as data.
#   resolveEcosystemSrc  the layered ecosystem-source resolution:
#                        caisson-core's `resolve` (the explicit
#                        argument, then the `<name>` that the
#                        `defaultEcosystemSrc` function of the mkLib
#                        call returns, then the pinned
#                        source with exactly the declared name), with
#                        the miss interpreted here, where the
#                        integration knows what to say; the resolver
#                        itself never formats a message, because a miss
#                        is the plain value null. The declarations and
#                        dependencies are read from the manifest the
#                        caller passes: a configuration passes its own
#                        manifest, which records the dependencies the
#                        configurations it is declared inside add, and
#                        what is declared on the lib itself (its
#                        package configs and library entries) reads
#                        the manifest of the lib, the default. A
#                        manifest-less composition resolves only the
#                        explicit argument.
#   coreModules          the selections every integration draws
#   defaultModuleImports from the registry of its class, by entry name:
#                        every entry named `core` (the local `core` and
#                        a consumed project's `<project>/core`) is the
#                        framework module of the class, forced into
#                        the modules of every configuration of the
#                        class before anything the configuration
#                        selects; every entry named `default`,
#                        likewise, is the default default, what
#                        `moduleImports` selects when the
#                        configuration names nothing. Any project a
#                        composition lists may register either, for any
#                        class: a `core` is the big hammer, for a module
#                        the class cannot function without; a `default`
#                        is what the project gives every configuration
#                        of the class unless it selects otherwise.
#   frameworkModules     the framework module of a class, forced into
#                        the modules of every configuration of the
#                        class: the core of caisson
#                        itself for the class, which declares the
#                        manifest, the options that declare child
#                        configurations and `caisson.exports`, followed by
#                        `coreModules` of the registry.
#   mkModuleConfiguration
#                        a configuration that is a module evaluation,
#                        from the evaluator step of an integration.
#                        Configurations of any integration can be
#                        nested in a module configuration: the
#                        configurations its modules declare are its
#                        children, and it exports to its parent
#                        those it selects.
{ closure-lib, mkLibOverlay, ... }:
{

  # These functions use `builtins`, the list, attribute set, string and
  # function helpers of caisson-core (`caisson-core.lists` and its
  # neighbours), and functions of the library of nixpkgs that they
  # read from the composed library, such as `splitString`, `hasPrefix`,
  # and `escapeShellArg`. So this overlay imports the library of
  # nixpkgs by the key `nixpkgs-lib`, and a library that holds it needs
  # a source for that library, the `nixpkgs-lib` of its dependencies.
  # It also imports the names of the framework under `lib.caisson`, so
  # a library that holds an integration holds those names.
  imports = [
    ((mkLibOverlay ../nixpkgs-lib) // { key = "nixpkgs-lib"; })
    ((mkLibOverlay ../framework) // { key = "framework"; })
  ];

  overlay =
    final: prev:
    let

      inherit (final.caisson-core.lists)
        unique
        zipListsWith
        init
        last
        ;
      inherit (final.caisson-core.attrsets) genAttrs filterAttrs;
      inherit (final.caisson-core.strings) hasInfix;
      inherit (final.caisson-core.functions) functionArgs setFunctionArgs;

      # The source a configuration's `ecosystemSrc` selects: the
      # argument is a function of the dependencies passed to mkLib, as
      # `defaultEcosystemSrc` on mkLib is, so a configuration chooses
      # among the dependencies the flake pins. Null when the configuration
      # passes none. `manifest` is the manifest whose `dependencies` it
      # selects from, the manifest of the configuration.
      selectedEcosystemSrc =
        context: manifest: explicit:
        if explicit == null then
          null
        else if builtins.isFunction explicit then
          explicit (manifest.dependencies or { })
        else
          throw (notAFunctionRefusalOf context explicit);

      # The message that refuses an `ecosystemSrc` that is not a
      # function, or null where it is one or is absent.
      notAFunctionRefusalOf =
        context: explicit:
        if explicit == null || builtins.isFunction explicit then
          null
        else
          ''
            ${context}: `ecosystemSrc` is a function of the dependencies passed to mkLib that
            returns the source to use, `ecosystemSrc = dependencies: dependencies.<name>;`,
            but got a ${builtins.typeOf explicit}.
          '';

      resolveEcosystemSrc =
        ecosystem: args:
        let
          refusal = ecosystemSrcRefusalOf ecosystem args;
        in
        if refusal == null then resolvedEcosystemSrc ecosystem args else throw refusal;

      # The message that refuses the source `resolveEcosystemSrc`
      # resolves from the same arguments, or null where the source holds
      # every file and publishes every attribute the ecosystem lists. An
      # `ecosystemSrc` that is not a function is refused before any
      # source is resolved (`notAFunctionRefusalOf`). A miss throws, as
      # in `resolveEcosystemSrc`. The account of a
      # source (`ecosystemAccountOf`) carries it as `refusal`, which
      # `mkModuleConfiguration` reads to confine a refused source to
      # the configuration that reads it.
      ecosystemSrcRefusalOf =
        {
          # the integration's name for its ecosystem, e.g. "nixpkgs"
          name,
          # names the caller in the messages, e.g. "caisson.nixos"
          context,
          # the files the integration reads directly from the source,
          # not those a listed file loads, each a path relative to its
          # root, or a list of such paths of which the source holds one
          holds,
          # the attributes the integration reads from the source, each
          # a list of names
          publishes ? [ ],
        }@ecosystem:
        {
          explicit ? null,
          manifest ? final.caisson-core.libManifest or { },
        }@args:
        let
          notAFunction = notAFunctionRefusalOf context explicit;
        in
        if notAFunction != null then
          notAFunction
        else
          checkEcosystemSrc {
            inherit context holds publishes;
            key = name;
            what = ecosystemUserOf manifest;
            source = ecosystemSourceOf (
              ecosystemAccountOf { inherit name context; } { inherit explicit manifest; }
            );
          } (resolvedEcosystemSrc ecosystem args);

      # The source the layered resolution finds, unchecked, or the miss.
      resolvedEcosystemSrc =
        { name, context, ... }:
        {
          explicit ? null,
          manifest ? final.caisson-core.libManifest or { },
        }:
        let
          resolved = final.caisson-core.resolve {
            inherit name;
            explicit = selectedEcosystemSrc context manifest explicit;
            defaults = manifest.defaultEcosystemSrc or { };
            dependencies = manifest.dependencies or { };
          };
        in
        if resolved != null then
          resolved
        else
          throw ''
            ${context}: no ${name} ecosystem source. Select one with
            `ecosystemSrc = dependencies: dependencies.<name>;` on the configuration,
            return a `${name}` from the `defaultEcosystemSrc` function of the
            mkLib call, or pin a dependency named `${name}` in the `dependencies` passed
            to mkLib.
          '';

      # The check of a resolved ecosystem source (./check-ecosystem-src.nix).
      checkEcosystemSrc = import ./check-ecosystem-src.nix;

      # What an ecosystem source is resolved for, from the manifest it
      # is resolved with, for the messages: a configuration, or the
      # library when the manifest is the manifest of the lib.
      ecosystemUserOf =
        manifest:
        let
          type = manifest.type or "lib";
          name = if manifest ? name && manifest.name != null then "`${toString manifest.name}`" else null;
          system = manifest.system or null;
        in
        if type == "lib" then
          if name == null then "the library" else "the library ${name}"
        else
          "the ${type} configuration ${if name == null then "at the caisson top" else name}${
            if system == null then "" else " for ${system}"
          }";

      # How a configuration came by an ecosystem source, from its
      # account (`ecosystemAccountOf`), for the messages.
      ecosystemSourceOf =
        account:
        let
          by = if account.from == "dependencies" then null else "`${account.from}`";
        in
        if account.source == null then
          "the source that ${by} gives"
        else if by == null then
          "the dependency `${account.source}`"
        else
          "the dependency `${account.source}`, which ${by} selects";

      # `src` when it is a flake, as Nix hands a flake input over and as
      # `pins.flake-compat` makes one, and null for any other source: a
      # path, a `flake = false` input, or a tree another pin system
      # fetched. A flake carries the source info of its tree beside
      # `outPath`: `rev` and `shortRev` for a clean git tree,
      # `dirtyRev` and `dirtyShortRev` for a dirty one, and
      # `lastModifiedDate`. The evaluators of the nixos and darwin
      # classes read it to add what `nixosSystem` and `darwinSystem`
      # add from the flake they are called from.
      flakeSourceOf = src: if builtins.isAttrs src && (src._type or null) == "flake" then src else null;

      # How a configuration came by the source of the ecosystem `name`, as
      # its manifest records it under `ecosystems.<name>`. It takes the
      # arguments `resolveEcosystemSrc` takes and follows the same
      # order. `from` names the declaration that supplied the source:
      # `ecosystemSrc` for the selection of the configuration,
      # `defaultEcosystemSrc` for the selection on mkLib, and
      # `dependencies` for the dependency the flake pins under exactly that name.
      # `source` is the name of that dependency among the pinned dependencies,
      # where `pin` records its revision, or null where a selection
      # builds the value in another way. Reading the account forces no
      # source a selection does not read.
      ecosystemAccountOf =
        {
          name,
          context,
          ...
        }@ecosystem:
        {
          explicit ? null,
          manifest ? final.caisson-core.libManifest or { },
        }:
        let
          dependencies = manifest.dependencies or { };
          account =
            if explicit != null then
              {
                from = "ecosystemSrc";
                source = final.caisson-core.selectedSourceName {
                  inherit dependencies;
                  selection = dependencies: selectedEcosystemSrc context { inherit dependencies; } explicit;
                };
              }
            else if (manifest.defaultEcosystemSrc or { }) ? ${name} then
              {
                from = "defaultEcosystemSrc";
                source = (manifest.defaultEcosystemSrcNames or { }).${name} or null;
              }
            else if dependencies ? ${name} then
              {
                from = "dependencies";
                source = name;
              }
            else
              resolvedEcosystemSrc ecosystem { inherit explicit manifest; };
        in
        # An ecosystem that lists what the integration reads carries
        # the refusal of its source, which the manifest does not record.
        if ecosystem ? holds then
          account // { refusal = ecosystemSrcRefusalOf ecosystem { inherit explicit manifest; }; }
        else
          account;

      named =
        leaf: name:
        let
          n = builtins.stringLength name;
          l = builtins.stringLength leaf;
        in
        name == leaf || (n > l && builtins.substring (n - l - 1) (l + 1) name == "/${leaf}");

      select =
        leaf: registry:
        builtins.map (name: registry.${name}) (builtins.filter (named leaf) (builtins.attrNames registry));

      # The framework module of `class`, over the registry of the
      # class in the composition an evaluation runs in. The core of
      # caisson itself is read from the closure, so it is there
      # however the integration was registered. A class that caisson
      # registers no `core` for, such as the class of an integration
      # that a project adds to `lib.caisson`, gets the options of
      # caisson and the checks at the top level of its options, as the
      # `core` of the `nixos` class imports them.
      frameworkModules =
        class: registry:
        [
          {
            key = "caisson.${class}";
            imports = [
              (closure-lib.caisson.modules.${class}.core or {
                imports = [
                  closure-lib.caisson.modules.generic.caisson
                  closure-lib.caisson.modules.generic.top-level-checks
                ];
              }
              )
            ];
          }
        ]
        ++ select "core" registry;

      # The module of a configuration of the integration `integration`
      # named `name`, in the evaluation whose lib is `lib`:
      # `configModule` when the configuration was given one, else the
      # configuration registered under its name for that integration
      # (`lib.caisson.configs.<integration>.<name>`). A nixos-minimal
      # configuration named `small` takes `configs/nixos-minimal/small`
      # and never `configs/nixos/small`. A configuration with no name is
      # a caisson top whose mkLib call passes no `name`. It has no config
      # module, and returns null, when nothing is registered for its
      # integration, as in a project that only registers modules. With
      # configurations registered for its integration, it is refused,
      # with their names: the `name` left out of mkLib would otherwise
      # evaluate an empty caisson top. A named configuration
      # with nothing registered under its name is refused, with the
      # names that are registered, so a misspelled name fails here
      # rather than evaluating an empty configuration. A configuration
      # takes no file by its name that it or a configuration it is
      # nested in took by its name: the file of a configuration is not
      # available to the configurations nested inside it. A file that
      # declares a configuration of its integration under its own name,
      # or two files that declare each other's configurations, would
      # otherwise nest without end. The configurations above are read
      # from `ancestors` of the manifest of the evaluation
      # (`lib.caisson-core.evalManifest`), each with the `configGroup`
      # it took its file from by its name (`mkModuleConfiguration`). Such
      # a configuration is refused, with the configuration above that
      # took the file, whether or not it is `optional`. A configuration
      # given `configModule` is not checked, and the file stays
      # registered for everything else that reads the registry. With `optional`,
      # it has no config module and returns null: the structural
      # integration passes it for a nested configuration and for a
      # caisson top with nothing registered for the integration, and
      # the nixpkgs config `default` passes it. A
      # configuration declared with no config module passes
      # `configModule = { };`. A module given is returned as it was
      # given, except an inline module, which is returned with a
      # `_file` that names it as the inline module of the
      # configuration, with its path (`inlineModuleFile`), so the
      # errors of the module system about its definitions name it.
      # Every entry of the registry is keyed
      # `configs.<integration>.<name>@<project>` (`lib.caisson.configs`),
      # so the `declaration` event of a module from the registry names
      # its entry, whether it was taken here or given
      # (`declarationEventsOf`).
      configModuleOf =
        {
          lib,
          integration,
          name,
          configModule ? null,
          optional ? false,
        }:
        let
          configs = lib.caisson.configs or { };
          registered = configs.${integration} or { };
          names = builtins.attrNames registered;
          # The configuration above this one that took the file
          # registered under `name` by its name, null for none.
          manifest = lib.caisson-core.evalManifest or null;
          takenAbove =
            if manifest == null then
              null
            else
              final.findFirst (
                above: (above.name or null) == name && (above.configGroup or null) == integration
              ) null (manifest.ancestors or [ ]);
          # The groups of the registry that name no integration and hold
          # an entry under the name of the configuration. Reading such
          # an entry raises the error that says where it belongs.
          misplaced = builtins.filter (
            group:
            let
              value = (lib.caisson or { }).${group} or null;
            in
            !(builtins.isAttrs value && value ? class && value ? mkConfiguration) && configs.${group} ? ${name}
          ) (builtins.attrNames configs);
          # Whether a module given is inline: a function, or an attribute
          # set with no `_file` and no `key`. A file, and a module from
          # the registry, which carries its key, keep the file they
          # have.
          isInline =
            module:
            !(builtins.isPath module || builtins.isString module)
            && !(builtins.isAttrs module && (module ? _file || module ? key));
          # An inline module with the `_file` `file`, where the module
          # has none. The module stays where it was given, so its
          # definitions merge in the order of the modules beside it: an
          # attribute set gains the attribute, and a function returns
          # its module with it where it returns an attribute set. A
          # function that returns anything else returns it unchanged,
          # so the module system refuses it as it refuses any module
          # that does not look like a module.
          withFileOnSet =
            file: module:
            if builtins.isAttrs module && !(module ? _file) then module // { _file = file; } else module;
          withFile =
            file: module:
            if final.isFunction module then
              final.setFunctionArgs (args: withFileOnSet file (module args)) (final.functionArgs module)
            else
              withFileOnSet file module;
        in
        if configModule != null then
          if manifest != null && isInline configModule then
            withFile (inlineModuleFile manifest) configModule
          else
            configModule
        else if name == null then
          if optional || names == [ ] then
            null
          else
            refusalModule ''
              caisson: the ${integration} configuration at the caisson top has no name, since the mkLib call
              passes no `name`, and it is given no `configModule`. The configurations
              registered for ${integration} are ${builtins.concatStringsSep ", " names}.
              Set `name` in the mkLib call to the name of the configuration registered
              as the caisson top, pass the module as `configModule`, or pass
              `configModule = { };` to declare the caisson top with no config module.
            ''
        else if registered ? ${name} then
          if takenAbove == null then
            registered.${name}
          else
            refusalModule ''
              caisson: the ${integration} configuration `${name}` at ${showNamePath (final.caisson-core.namePathOf manifest)}
              is given no `configModule`, and the configuration registered under its name,
              at configs/${integration}/${name}, is the file of the ${takenAbove.type} configuration `${name}`
              it is nested in, at ${showNamePath (final.caisson-core.namePathOf takenAbove)}. The file of a configuration is not
              available to the configurations nested inside it, so that a configuration
              does not nest itself without end.
              Declare the nested configuration under another name, or pass its module as `configModule`.
            ''
        else if optional then
          null
        else if misplaced != [ ] then
          refusalModuleRaising configs.${builtins.head misplaced}.${name}
        else
          refusalModule ''
            caisson: the ${integration} configuration `${name}` is given no `configModule`, and
            no configuration is registered under its name, at configs/${integration}/${name}.
            The configurations registered for ${integration} are ${
              if names == [ ] then "none" else builtins.concatStringsSep ", " names
            }.
            Register the configuration under its name, pass the module as `configModule`, or
            pass `configModule = { };` to declare the configuration with no config module.
          '';

      # A module an integration adds to the modules of a configuration, keyed
      # `key` (`caisson.<class>.<purpose>`) and named by the file `file`
      # (`caisson-<class>:<purpose>`). The wrapper carries the file, so
      # its `declaration` event names it even where `module` is a
      # function, and the key names the module in the history of the
      # evaluation.
      caissonModule =
        {
          key,
          file,
          module,
        }:
        {
          inherit key;
          _file = file;
          imports = [ module ];
        };

      # A stand-in, in the `modules` an integration's `evaluate` returns,
      # for the module list of the ecosystem, where the evaluator
      # receives that list: it is recorded as a single `declaration`
      # event, keyed `key` (`nixos`), from the file `file` of the
      # source `project` (`nixpkgs`), rather than an event for each of
      # its modules.
      ecosystemUnit =
        {
          key,
          project,
          file,
        }:
        {
          _type = "caisson-ecosystem-unit";
          inherit key project file;
        };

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

      # The parts of the key of a module of the registry,
      # `modules.<class>.<name>@<project>`: the registry key and the
      # project that registered the module, null where the library
      # names no project. The project is what follows the last `@`, so
      # a registry name may hold an `@` of its own.
      registryPartsOf =
        key:
        let
          parts = final.splitString "@" key;
          registered = final.last parts;
          split = builtins.length parts >= 2;
        in
        {
          key = if split then builtins.concatStringsSep "@" (final.init parts) else key;
          project = if !split || registered == "" then null else registered;
        };

      # The registry key of a module of the registry, null for any
      # other module.
      registryKeyOf =
        module:
        if builtins.isAttrs module && final.hasPrefix "modules." (module.key or "") then
          (registryPartsOf module.key).key
        else
          null;

      # The key of the module that a registered module wraps,
      # `registered.modules.<class>.<name>@<project>` (`keyedModules`),
      # null where it wraps none. `module` is a module of the registry
      # or a node of an import graph, which holds the modules it
      # imports in the same place.
      innerKeyOf =
        module:
        let
          imported = if builtins.isAttrs module then module.imports or [ ] else [ ];
          first = if imported == [ ] then null else builtins.head imported;
          key = if builtins.isAttrs first then first.key or null else null;
        in
        if builtins.isString key && final.hasPrefix "registered.modules." key then key else null;

      # The key of a registered module in the registry of the library
      # `lib`, the library of the configuration whose record names the
      # module, null for a module that is not from a registry. `module`
      # is a module of a registry or a node of an import graph. The key
      # it carries, `modules.<class>.<name>@<project>`, names it as the
      # registry it was read from names it. The key of the module it
      # wraps names it as the registry of the project that registered
      # it names it, whichever registry it was read from
      # (`innerKeyOf`).
      #
      # A module read from another registry carries the key of that
      # registry: the NixOS module `default` of caisson adds
      # `nixos-parent` from the library of caisson, where it has no
      # prefix. The result is the key of the entry of `lib` that wraps
      # the same module, `modules.homeManager.caisson/nixos-parent` in a
      # library that lists caisson as `caisson`. So a key with no prefix
      # names an entry that the library registers itself.
      #
      # A module that no entry of `lib` wraps is keyed by the key of the
      # module it wraps, `registered.modules.<class>.<name>@<project>`,
      # with its name in the registry of the project that registered it,
      # as `registered.modules.homeManager.extra@elsewhere`. A key of an
      # entry of `lib` starts with `modules.`, whatever the name of the
      # entry holds, so this key names no entry of `lib`. A project name
      # holds no `@`, so the project is what follows the last `@`.
      #
      # Applied to `lib` alone, it indexes the registry of `lib` once
      # for every module it is then applied to.
      readerKeyOf =
        lib:
        let
          registries = lib.caisson.modules or { };
          # The number of `/` in a registry name: 0 for an entry `lib`
          # registers itself, 1 for an entry of a project it lists, and
          # more for an entry that such a project re-exports.
          depthOf = name: builtins.length (builtins.filter builtins.isList (builtins.split "/" name));
          # By class, the name of each entry of `lib` by the inner key
          # of the module it wraps. Entries that wrap the same module
          # share an inner key: an entry of a listed project and the
          # same entry re-exported by another listed project. The name
          # with the fewest `/` names the module, and of names with as
          # many, the first in order.
          namesByInnerKey = builtins.mapAttrs (
            _class: registry:
            builtins.listToAttrs (
              builtins.sort (a: b: depthOf a.value < depthOf b.value) (
                builtins.concatMap (
                  name:
                  let
                    inner = innerKeyOf registry.${name};
                  in
                  if inner == null then
                    [ ]
                  else
                    [
                      {
                        name = inner;
                        value = name;
                      }
                    ]
                ) (builtins.attrNames registry)
              )
            )
          ) registries;
        in
        module:
        let
          key = builtins.unsafeDiscardStringContext (toString module.key);
          parts = registryPartsOf key;
          matched = builtins.match "modules\\.([^.]+)\\.(.*)" parts.key;
          class = builtins.head matched;
          name = builtins.elemAt matched 1;
          inner = innerKeyOf module;
          names = namesByInnerKey.${class} or { };
        in
        if registryKeyOf module == null then
          null
        else if matched == null then
          parts.key
        else if ((registries.${class} or { }).${name}.key or null) == key then
          parts.key
        else if inner == null then
          parts.key
        else if names ? ${inner} then
          "modules.${class}.${names.${inner}}"
        else
          inner;

      # A selection of modules of `class` applied to `lib`, the lib of
      # the configuration it selects for. A selection is a function of
      # that lib that returns a list of registered modules. `name` is
      # the argument or the option that gives the selection, and
      # `context` names where it is given, for the message of a
      # selection that is not a function or returns no list, or that
      # holds a module of the registry of another class. A selection
      # that is not a function or returns no list selects a
      # `refusalModule` alone, so the configuration is evaluated
      # without it and its outputs alone fail.
      #
      # Guard: a module of the registry whose class
      # (`classOfModule`) is not `class` is refused with its registry
      # key and its class. The selection holds a `refusalModule` in its
      # place, so the configuration is evaluated without it and the
      # outputs of the configuration alone fail. A module of the class
      # generic states no class, so any selection takes it. A module
      # that is not from the registry is taken as it is.
      appliedSelection =
        {
          context,
          name,
          class,
        }:
        lib: selection:
        let
          shape = "`${name} = lib: [ lib.caisson.modules.${class}.<name> ];`";
          checked =
            module:
            let
              key = registryKeyOf module;
              stated = if key == null then null else classOfModule module;
            in
            if stated == null || stated == class then
              module
            else
              refusalModule ''
                ${context}: `${name}` selects the registered module `${key}`,
                a module of the class `${stated}`, and the selection takes modules of the class `${class}`.
              '';
          selected = selection lib;
        in
        if !final.isFunction selection then
          [
            (refusalModule ''
              ${context}: `${name}` is a function that receives the lib of the
              configuration and returns a list of registered modules, ${shape},
              but got a ${builtins.typeOf selection}.
            '')
          ]
        else if !builtins.isList selected then
          [
            (refusalModule ''
              ${context}: `${name}` is a function that receives the lib of the
              configuration and returns a list of registered modules, ${shape},
              but it returned a ${builtins.typeOf selected}.
            '')
          ]
        else
          builtins.map checked selected;

      # The default selection of `class` for a configuration, by the
      # rule of `moduleImportsOf`, as `{ module; entry; }` pairs: each
      # entry of `registry` named `default`, with a null `entry`, then
      # each module the levels above added, with the addition that
      # added it (`{ select; level; file; }`, marked `nearest` or
      # `direct` where it came from `caisson.forNearestChildren` or
      # `caisson.forDirectChildren`).
      #
      # Guard: a default holds registry entries alone, so every module
      # in it has a key and an origin. A module with no registry key, an
      # inline module, is refused with the level and the file that added
      # it: a `refusalModule` stands in its place, so the configuration
      # is evaluated without it and its outputs alone fail.
      defaultSelectionOf =
        class:
        { lib, manifest }:
        registry:
        let
          containerOf =
            entry:
            if entry.nearest or false then
              "caisson.forNearestChildren"
            else if entry.direct or false then
              "caisson.forDirectChildren"
            else
              "caisson.forChildren";
          levelOf =
            entry:
            if (entry.level or [ ]) == [ ] then
              "the caisson top"
            else
              "the configuration `${showPath entry.level}`";
          fileOf =
            entry:
            if (entry.file or null) == null then
              "a file caisson does not know"
            else
              showDefinitionFile entry.file;
          checked =
            what: pair:
            if isRefusalModule pair.module then
              pair
            else if registryKeyOf pair.module == null then
              pair
              // {
                module = refusalModule ''
                  The default selection of the ${class} class holds a module with no registry key,
                  ${what}. A default selection holds registry entries alone, so that every
                  module in it has a key and an origin. Register the module, in the
                  `modules` field of the mkLib call or in a project the mkLib call lists,
                  and add it by reference, as `lib.caisson.modules.${class}.<name>`.
                '';
              }
            else
              pair;
        in
        builtins.map (
          name:
          checked "the registry entry `${name}`" {
            module = registry.${name};
            entry = null;
          }
        ) (builtins.filter (named "default") (builtins.attrNames registry))
        ++ builtins.concatMap (
          entry:
          builtins.map
            (
              module:
              checked
                "added by ${levelOf entry} through `${containerOf entry}.extraDefaultModuleImports.${class}` in ${fileOf entry}"
                {
                  inherit module entry;
                }
            )
            (
              appliedSelection {
                context = "${levelOf entry}, in ${fileOf entry}";
                name = "${containerOf entry}.extraDefaultModuleImports.${class}";
                inherit class;
              } lib entry.select
            )
        ) (manifest.defaultModuleImports.${class} or [ ]);

      # `modules` as an integration returns it for its `declaration`
      # events, when the list it hands the evaluator names modules of
      # the ecosystem by their files in the source `src`: each such
      # module is an `ecosystemUnit` of the source `name`, keyed by
      # that name, with its file inside the source.
      inEcosystem =
        { name, src }:
        builtins.map (
          module:
          let
            string = if builtins.isPath module || builtins.isString module then toString module else null;
            prefix = "${toString src}/";
          in
          if string != null && final.hasPrefix prefix string then
            ecosystemUnit {
              key = name;
              project = name;
              file = final.removePrefix prefix string;
            }
          else
            module
        );

      # The `declaration` events of a configuration: an event for each
      # element of `modules`, the list the integration hands the
      # evaluator, in that order, with the module list of the ecosystem
      # as the single event of its `ecosystemUnit`. A module selected
      # from the registry carries its registry key in its module key
      # (`lib.caisson.modules`): the event is keyed by the registry key,
      # with the name the registry it was read from gives the entry, and
      # its origin is the project that registered the module and the
      # file of the module, where the module has a file. An entry of a
      # listed project read from the registry of the flake is therefore
      # `modules.<class>.<project>/<name>`, and the same entry read from
      # the library of that project is `modules.<class>.<name>`. A
      # configuration module taken from the registry of configurations
      # is keyed `configs.<integration>.<name>` (`configModuleOf`): the event
      # carries that key, and its origin is the project of the lib and
      # the file of the registered configuration. A module of caisson
      # itself is keyed `caisson.<…>`, and its project is caisson. A
      # module given as a path is keyed by the path, and any other
      # module by its position in the list, `inline/<index>`, with the
      # file the module names, where it names a file. Every module
      # caisson adds is keyed, so an `inline/<index>` event is a module
      # the configuration was given as a value. A file inside
      # a source in the Nix store is written relative to that source,
      # the way a project's files are named in the project. `lib` is the
      # lib the configuration is evaluated over.
      declarationEventsOf =
        { lib, modules }:
        let
          libManifest = lib.caisson-core.libManifest or { };
          project = libManifest.name or null;
          # The file of a module, looking through the wrappers that key
          # a module and import it alone.
          fileOf =
            module:
            if builtins.isPath module || builtins.isString module then
              inSource module
            else if builtins.isAttrs module && module ? _file then
              inSource module._file
            else if builtins.isAttrs module && builtins.length (module.imports or [ ]) == 1 then
              fileOf (builtins.head module.imports)
            else
              null;
          keyed = prefix: module: builtins.isAttrs module && lib.hasPrefix prefix (module.key or "");
          eventOf =
            index: module:
            {
              operation = "declaration";
            }
            // (
              if (module._type or null) == "caisson-ecosystem-unit" then
                {
                  inherit (module) key;
                  origin = {
                    inherit (module) project file;
                  };
                }
              else if keyed "modules." module then
                let
                  registered = registryPartsOf module.key;
                in
                {
                  inherit (registered) key;
                  origin = {
                    inherit (registered) project;
                    file = fileOf module;
                  };
                }
              else if keyed "configs." module then
                let
                  registered = registryPartsOf module.key;
                in
                {
                  inherit (registered) key;
                  origin = {
                    project = if registered.project == null then project else registered.project;
                    file = fileOf module;
                  };
                }
              else if keyed "caisson." module then
                {
                  inherit (module) key;
                  origin = {
                    project = "caisson";
                    file = fileOf module;
                  };
                }
              else if builtins.isPath module then
                {
                  key = inSource module;
                  origin = {
                    inherit project;
                    file = inSource module;
                  };
                }
              else
                {
                  key = "inline/${toString index}";
                  origin = {
                    inherit project;
                    file = fileOf module;
                  };
                }
            );
        in
        lib.imap0 eventOf modules;

      # How a configuration of the class `class`, constructed with `args`,
      # selected its modules, as its manifest records it in
      # `moduleImports`:
      #
      # - `act`: `default` when the configuration took the default of
      #   the class, `appended` when it gave `extraModuleImports`
      #   alone, and `reset` when it gave `moduleImports`, which
      #   replaces the default;
      # - `position`: where the configuration gave `moduleImports` or
      #   `extraModuleImports`, the file and line number, null for
      #   `default`;
      # - `default`: the default selection of the class for this
      #   configuration, whatever the act, as
      #   `{ key; level; file; }` entries: first the entries of the
      #   registry named `default`, with a null `level` and `file`,
      #   then what each level above added
      #   (`caisson.forChildren.extraDefaultModuleImports`), with the
      #   name path of the level and the file that defines it, then
      #   what each level above added for the nearest configurations of
      #   the class where this configuration is one of them
      #   (`caisson.forNearestChildren.extraDefaultModuleImports`), with
      #   its level and file and `nearest = true`, then what the parent
      #   added for its direct children
      #   (`caisson.forDirectChildren.extraDefaultModuleImports`), with
      #   its level and file and `direct = true`;
      # - `selected`: the registry keys of the modules selected, null
      #   for a module that is not from the registry.
      #
      # Each key is the key of the module in the registry of `lib`, the
      # library of this configuration (`readerKeyOf`), whichever
      # library the module was read from.
      selectionAccountOf =
        { class, args, ... }:
        { lib, manifest }:
        let
          registry = lib.caisson.modules.${class} or { };
          # A refused module (`appliedSelection`) has no key; its
          # entry fails with the refusal where it is read.
          keyOf = module: if isRefusalModule module then raiseRefusal module else readerKeyOf lib module;
          given = args.moduleImports or null;
          extra = args.extraModuleImports or null;
          given' =
            if given != null then
              "moduleImports"
            else if extra != null then
              "extraModuleImports"
            else
              null;
        in
        {
          act =
            if given != null then
              "reset"
            else if extra != null then
              "appended"
            else
              "default";
          position = if given' == null then null else positionOf (builtins.unsafeGetAttrPos given' args);
          default = builtins.map (
            pair:
            if pair.entry == null then
              {
                key = keyOf pair.module;
                level = null;
                file = null;
              }
            else
              {
                key = keyOf pair.module;
                inherit (pair.entry) level file;
              }
              // (if pair.entry.nearest or false then { nearest = true; } else { })
              // (if pair.entry.direct or false then { direct = true; } else { })
          ) (defaultSelectionOf class { inherit lib manifest; } registry);
          selected = builtins.map keyOf (moduleImportsOf class { inherit lib manifest; } args registry);
        };

      # The arguments a configuration, constructed with `args`, handed
      # to its evaluator as it gave them, as its manifest records them
      # in `evaluatorArgs`. The `WithEcosystemArgs` variant takes
      # `ecosystemArgs`, which the integration merges over the
      # evaluator's call last. When the configuration gave it, the
      # record holds under `ecosystemArgs`:
      #
      # - `names`: the names of the attributes it gave;
      # - `position`: where the configuration gave it, the file and
      #   line number.
      #
      # The record holds the names alone, since a value may be a
      # function or a whole package set. A configuration that gave
      # none records `{ }`.
      evaluatorArgsAccountOf =
        args:
        let
          accountOf =
            argument:
            let
              given = args.${argument} or null;
              position = positionOf (builtins.unsafeGetAttrPos argument args);
            in
            if given == null then
              [ ]
            else
              [
                {
                  name = argument;
                  value = {
                    names = builtins.attrNames given;
                    inherit position;
                  };
                }
              ];
        in
        builtins.listToAttrs (accountOf "ecosystemArgs");

      # The special arguments of an evaluation: `supplied`, those the
      # integration hands its ecosystem's modules (`lib` first among
      # them), joined by those the `WithEcosystemArgs` variant gives
      # under `attr` of its `ecosystemArgs`, the name the evaluator
      # takes them under (`specialArgs` for eval-config,
      # `extraSpecialArgs` for home-manager). A name the integration
      # supplies is refused: `specialArgs.lib` would take the
      # constructors away from every module while looking like a lib.
      # `context` names the entry point for the message.
      #
      # The result holds `value`, the special arguments to hand the
      # evaluator, and `modules`, the modules to add to the modules of
      # the evaluation. For a refused name, `value` holds what the
      # integration supplies, and `modules` holds a `refusalModule`
      # with the refusal: the configuration is evaluated as it would
      # be without the name, which is enough to find its child
      # configurations, and its outputs alone fail. `modules` is empty
      # where nothing is refused.
      ecosystemSpecialArgsOf =
        {
          context,
          attr ? "specialArgs",
        }:
        supplied: args:
        let
          ecosystemArgs = if (args.ecosystemArgs or null) == null then { } else args.ecosystemArgs;
          given = ecosystemArgs.${attr} or { };
          clashes = builtins.filter (name: supplied ? ${name}) (builtins.attrNames given);
        in
        {
          value = given // supplied;
          modules =
            if clashes == [ ] then
              [ ]
            else
              [
                (refusalModule ''
                  ${context}: `ecosystemArgs.${attr}` names ${
                    builtins.concatStringsSep ", " (builtins.map (name: "`${name}`") clashes)
                  }, which caisson supplies to the modules of the configuration. Pass the value
                  another way: a fact through a lib overlay entry, a module argument through
                  `_module.args` in a module.
                '')
              ];
        };

      # The `ecosystemArgs` of `args` without `attr`, the special
      # arguments `ecosystemSpecialArgsOf` has already joined: what the
      # integration merges over the evaluator's call last. `{ }` when
      # the configuration gave none.
      ecosystemArgsBeside =
        {
          attr ? "specialArgs",
        }:
        args:
        if (args.ecosystemArgs or null) == null then
          { }
        else
          builtins.removeAttrs args.ecosystemArgs [ attr ];

      # The selection of a configuration over the registry of its class,
      # from the arguments of the configuration, as a function of that
      # registry: what `moduleImports` selects, and with none
      # given the default of the class, every entry named `default`
      # followed by what the configurations above it added for the
      # class (`caisson.forChildren.extraDefaultModuleImports`), then
      # what they added for the nearest configurations of the class
      # where this configuration is one of them
      # (`caisson.forNearestChildren.extraDefaultModuleImports`), then
      # what its parent added for its direct children
      # (`caisson.forDirectChildren.extraDefaultModuleImports`), each
      # applied to the lib of the configuration.
      #
      # `extraModuleImports` of the configuration is appended to
      # either: it adds to the selection where `moduleImports`
      # replaces it, so a configuration that adds a module keeps the
      # default of its class.
      #
      # `moduleImports` and `extraModuleImports` are functions of the
      # lib of the configuration, as every selection is, and name
      # registry entries through it:
      # `lib: [ lib.caisson.modules.nixos.<name> ]`. `registry` is the
      # registry of the class in that lib, whose entries named
      # `default` start the default.
      moduleImportsOf =
        class:
        { lib, manifest }:
        args: registry:
        let
          given = args.moduleImports or null;
          extra = args.extraModuleImports or null;
          applied =
            name:
            let
              position = builtins.unsafeGetAttrPos name args;
            in
            appliedSelection {
              context =
                if position == null then
                  "a ${class} configuration"
                else
                  "a ${class} configuration, in `${inSource position.file}` at line number ${toString position.line}";
              inherit name class;
            } lib;
        in
        (
          if given != null then
            applied "moduleImports" given
          else
            builtins.map (pair: pair.module) (defaultSelectionOf class { inherit lib manifest; } registry)
        )
        ++ (if extra == null then [ ] else applied "extraModuleImports" extra);

      # The package sets available to a configuration, by package config
      # name: the package configs its manifest holds, each projected to
      # its set for `system`. `context` names the entry point and `what`
      # the configuration, for the message of a config that builds no
      # set for that system.
      pkgSetsForSystem =
        { context, what }:
        manifest: system:
        builtins.mapAttrs (
          name: config:
          (config.children.nixpkgs.${system} or (throw ''
            ${context}: the package config `${name}` builds no set for ${system},
            which ${what} needs. Add the system to `caisson.nixpkgs.systems`
            in the config's module.
          '')
          ).value
        ) (manifest.pkgSets or { });

      # The package set a configuration runs on: the package set
      # selection that applies to its manifest, applied to the package
      # sets available to it. A selection is a function that receives
      # those sets, as an attribute set by package config name, and
      # returns the set to run on. The `defaultPkgs` argument of a
      # constructor makes a selection for that configuration. The
      # configurations nested in it run on the selected
      # set unless they or a configuration between them select another
      # (`mkModuleConfiguration` records it). A configuration that
      # passes none runs on what the nearest configuration above it
      # selected. Where no configuration from the caisson top down to this
      # configuration selected, it runs on the set named `default`. Every integration
      # whose configurations run on a package set selects it here. An
      # error from the selection, or from the set it gives, names the
      # configuration and the package sets available to it.
      pkgSetOf =
        { context, what }:
        manifest: pkgSets:
        builtins.addErrorContext (pkgSetSelectionContext what pkgSets) (
          if (manifest.defaultPkgs or null) != null then
            manifest.defaultPkgs pkgSets
          else
            pkgSets.default or (throw ''
              ${context}: ${what} runs on the package set named `default`,
              since no configuration from the caisson top down to it selects one, and the
              package sets available here are ${
                if pkgSets == { } then "none" else builtins.concatStringsSep ", " (builtins.attrNames pkgSets)
              }. Declare a package config named `default` with `pkgSets` on mkLib,
              or select a set where a configuration is constructed
              (`defaultPkgs = pkgSets: pkgSets.<name>;`).
            '')
        );

      # The error context of a package set selection: the configuration
      # `what` and the names of the package sets `pkgSets` it selects
      # from.
      pkgSetSelectionContext =
        what: pkgSets:
        "while selecting the package set that ${what} runs on, from the package sets ${
          if pkgSets == { } then "(none)" else builtins.concatStringsSep ", " (builtins.attrNames pkgSets)
        }";

      # Which package config a configuration runs on, as its manifest
      # records it under `pkgSet`. `name` is the name of the package
      # config whose set the selection that applies to `manifest` returns.
      # It is read from the selection applied to `pkgSets` tagged with
      # their names, so it is null where the selection returns a set it
      # builds in another way. `level` is the name path of the
      # configuration that made the selection: the configuration itself
      # when `own` says it was constructed with `defaultPkgs`, else the
      # nearest configuration above that selected for its child
      # configurations. Where no configuration selects,
      # `name` is `default` and `level` is null, as `pkgSetOf` runs the
      # configuration on the set named `default`. `perSystem` says
      # whether the configuration is evaluated per system. A
      # configuration evaluated once for every system runs on no single
      # set, so its `name` is null, and `pkgSets` is not read. `what`
      # names the configuration in the error context of the selection,
      # as it does for `pkgSetOf`.
      pkgSetAccountOf =
        {
          own,
          perSystem,
          what,
        }:
        manifest: pkgSets:
        let
          selection = manifest.defaultPkgs or null;
          tag = "_caissonPkgSetName";
          tagged = builtins.mapAttrs (name: set: set // { ${tag} = name; }) pkgSets;
          selected = builtins.addErrorContext (pkgSetSelectionContext what pkgSets) (selection tagged);
        in
        if selection == null then
          {
            name = if perSystem then "default" else null;
            level = null;
          }
        else
          {
            name =
              if !perSystem then
                null
              else if builtins.isAttrs selected then
                selected.${tag} or null
              else
                null;
            level = if own then final.caisson-core.namePathOf manifest else selectionLevelAbove manifest;
          };

      # The name path of the configuration above `manifest` that made
      # the package set selection that applies to `manifest`: the nearest
      # parent that selects for its child configurations with
      # `caisson.forChildren.defaultPkgs`, or else the level a parent
      # records for the selection it runs on. A system between a configuration
      # and its parent is passed over. Null where no configuration
      # above selects.
      selectionLevelAbove =
        manifest:
        let
          parent = manifest.parent or null;
        in
        if parent == null then
          null
        else if ((parent.forChildren or { }).defaultPkgs or null) != null then
          final.caisson-core.namePathOf parent
        else if parent ? pkgSet then
          parent.pkgSet.level
        else
          selectionLevelAbove parent;

      # The additions to the default selections that a container of
      # options gives, `caisson.forChildren` or
      # `caisson.forNearestChildren`, as caisson-core takes them: by
      # class, a list holding an entry for each definition of the class
      # that the value of the option is merged from, with the selection
      # it defines and its file. The definitions are those the module
      # system merges: `mkIf` and `mkMerge` are discharged, the
      # definitions of the highest priority (`mkOverride`, `mkDefault`,
      # `mkForce`) are kept, and they are sorted by `mkOrder`.
      # `containerOptions` are the options of the container and
      # `containerConfig` its values.
      additionsOf =
        containerOptions: containerConfig:
        let
          option = containerOptions.extraDefaultModuleImports;
        in
        builtins.mapAttrs (
          class: _selection:
          builtins.map
            (definition: {
              select = definition.value;
              file = inSource definition.file;
            })
            (final.modules.mergeDefinitions (option.loc ++ [ class ]) option.type.nestedTypes.elemType (
              builtins.concatMap (
                definition:
                if definition.value ? ${class} then
                  [
                    {
                      inherit (definition) file;
                      value = definition.value.${class};
                    }
                  ]
                else
                  [ ]
              ) option.definitionsWithLocations
            )).defsFinal
        ) containerConfig.extraDefaultModuleImports;

      # The names of the namespaces of the lib a configuration runs on, as
      # its manifest records them under `namespaces`: for each entry of
      # `lib.caisson`, the names of its attributes where it is an
      # attribute set and null where it is not, and the names of
      # `lib.caisson-core`. Names only, so nothing is forced past the
      # keys of the namespaces.
      namespacesOf =
        lib:
        let
          namesOf =
            value:
            let
              isSet = builtins.tryEval (builtins.isAttrs value);
            in
            if isSet.success && isSet.value then builtins.attrNames value else null;
        in
        {
          caisson = builtins.mapAttrs (_: namesOf) (lib.caisson or { });
          caisson-core = builtins.attrNames (lib.caisson-core or { });
        };

      # The dependencies of a configuration that adds `dependencies` to
      # those of its parent configuration, as its manifest records
      # them. A flake-parts configuration that holds the checks of a
      # flake declares the pins only its checks need this way, so the
      # pin file of the caisson top stays free of them:
      #
      #   caisson.children.flake-parts.checks =
      #     lib.caisson.flake-parts.mkConfiguration {
      #       dependencies =
      #         lib.caisson.pins.flake-compat
      #           lib.caisson.evalDataDirs.flake-pins.dev-dependencies;
      #     };
      #
      # `dependencies` of the record are the dependencies of the parent
      # with the added dependencies beside them, so the configuration
      # and the configurations nested in it are evaluated with
      # both. A name that the parent already pins keeps the dependency
      # of the parent: an added dependency cannot replace a dependency
      # of the caisson top. The added dependency of that name is
      # recorded in `shadowedDependencies` and is used nowhere. Its
      # entry in the pin files that hold it still serves the `follows`
      # lines written in those files, which can name only the inputs of
      # those files.
      #
      # Each added dependency keeps the `pin` its reader gave it, with
      # its pin files relative to the root of the caisson top, as mkLib
      # records the pin files of the dependencies of the caisson top.
      # `topside` reads the pin files of each dependency from there, so
      # a dependency added here is moved by the writer of its pin system
      # in the directory that holds those files. The caisson top passes
      # its dependencies to mkLib, so `dependencies` here is refused for
      # the configuration at the caisson top.
      dependencyRecordOf =
        {
          what,
          manifest,
          dependencies,
        }:
        let
          parent = manifest.parent;
          above = parent.dependencies or { };
          root = manifest.root or null;
          added =
            if (parent.type or "lib") == "lib" then
              throw ''
                caisson: ${what} is given `dependencies`. A configuration is given
                `dependencies` when it is nested in another configuration, and this
                configuration is the caisson top. Pass the dependencies of the caisson top
                to mkLib.
              ''
            else if dependencies == null then
              { }
            else if builtins.isAttrs dependencies then
              dependencies
            else
              throw ''
                caisson: ${what} takes `dependencies` as an attribute set of pinned
                dependencies by name, and was given a ${builtins.typeOf dependencies}.
                A pin reader returns them in that shape:

                  dependencies =
                    lib.caisson.pins.flake-compat
                      lib.caisson.evalDataDirs.flake-pins.dev-dependencies;
              '';
          relativeTo =
            prefix: dir:
            let
              path = builtins.toString dir;
              length = builtins.stringLength prefix;
            in
            if path == prefix then
              ""
            else if builtins.substring 0 (length + 1) path == prefix + "/" then
              builtins.substring (length + 1) (builtins.stringLength path) path
            else
              null;
          # The `outPath` of the root of a flake caisson top is read from
          # `self`, which forces the outputs of its flake, and those
          # publish the configurations declared inside it. The pin is
          # relativized inside the value of the dependency, so reading
          # the tree of a dependency or its other attributes does not
          # read the root. A pin directory inside the root's `path` or
          # its `outPath` is relative to the root, as mkLib records it;
          # `path` is read first, and `outPath` only for a directory
          # outside `path`.
          relativeToRoot =
            dir:
            let
              atPath = if (root.path or null) == null then null else relativeTo (builtins.toString root.path) dir;
            in
            if atPath == null then relativeTo (builtins.toString root.outPath) dir else atPath;
          relativizedPin =
            pin:
            let
              relative = if !(pin ? dir) || root == null then null else relativeToRoot pin.dir;
            in
            if relative == null then
              pin
            else
              builtins.removeAttrs pin [ "dir" ]
              // {
                files = builtins.mapAttrs (
                  _: file: if relative == "" then file else relative + "/" + file
                ) pin.files;
              };
          relativized =
            dependency:
            if dependency ? pin && dependency.pin != null then
              dependency // { pin = relativizedPin dependency.pin; }
            else
              dependency;
          # `upgrades` is an argument of mkLib alone, so an added
          # dependency with a `pin` carries the default updater mkLib
          # records for a dependency `upgrades` does not name: the pin
          # system's updater. A dependency without a `pin` has no pin
          # system to move it and is kept as it is, as mkLib keeps it.
          recorded =
            dependency:
            if builtins.isAttrs dependency && (dependency.pin or null) != null then
              relativized dependency
              // {
                upgrade = {
                  updater = "native";
                  args = { };
                  position = null;
                };
              }
            else
              dependency;
          shadowed = builtins.filter (name: above ? ${name}) (builtins.attrNames added);
        in
        {
          dependencies = above // builtins.mapAttrs (_: recorded) (builtins.removeAttrs added shadowed);
          shadowedDependencies = builtins.mapAttrs (_: recorded) (
            builtins.intersectAttrs (genAttrs shadowed (_: null)) added
          );
        };

      # A configuration that is a module evaluation. `type` is the
      # name of the integration and `perSystem` whether it evaluates a
      # configuration per system, as caisson-core.mkConfiguration
      # takes them. `evaluate` is the evaluator step of the
      # integration: it takes the lib and manifest the configuration is
      # evaluated with, `{ lib, manifest }`, and returns `value`, the
      # evaluation result as the evaluator returned it, `outputs`, the references into it that
      # the integration declares, `config` where the evaluated
      # options are not `value.config`, `options` where the options
      # are not `value.options`, and `confirm`, a function that
      # returns its argument where the configuration passes its check
      # of definitions of options that do not exist and its
      # assertions, and fails where it does not, as
      # `deferOptionCheck` returns it. An integration whose `value` is
      # the result of `evalModules`, read with the check on, may leave
      # `confirm` out, and the check and the assertions of `value`
      # decide. caisson then reads the options under `caisson` of its
      # configurations with the check on, so a refusal or a misspelled
      # option in any of them nested in a caisson top fails every
      # output of that caisson top. caisson passes the derivation of
      # every check of the configuration through `confirm`: the
      # default checks of the integration, the checks its modules
      # declare, and the checks of a test caisson top they declare.
      # A misspelled option, a failed assertion or a refused argument
      # (`refusalModule`) fails each of them where it is read, and the
      # names of the checks are read without the check. caisson reads
      # the options under `caisson` from the options of the
      # evaluation, and refuses a configuration whose `evaluate`
      # returns none of them. Its module
      # list carries `frameworkModules` of its class.
      #
      # The configurations its modules declare under
      # `caisson.children.<integration>`, of any integration,
      # are its children, and `caisson.exports`, which carries the
      # registry entries its selectors chose and the children it
      # exports, is its `exports` output. An integration whose
      # evaluator finalizes the children returns them as
      # `children`, by integration and then name, and they are its
      # children in place of those values. A deferred configuration
      # (`caisson-core.mkDeferredConfiguration`) finalizes its deferred
      # child configurations this way, with their part of its args.
      #
      # `evaluate` may also return `argsNeeded`, the args a deferred
      # configuration takes, and `discoverArgs`, the function of
      # `{ system }` that returns the program which finds them, or
      # null. The manifest carries both, as caisson-core describes
      # them. A configuration whose `evaluate` returns neither takes no
      # args.
      #
      # `defaultPkgs` is the selection of a package set the configuration
      # was constructed with, null when it was given none. It is
      # recorded on the manifest. The configuration runs on the selected
      # set, and so do the configurations nested in it unless they or a
      # configuration between them select another.
      #
      # `exportsTo` says how the configuration is published: `attrset`,
      # the output attribute set (`nixosConfigurations`), and `value`,
      # the function from the manifest of the configuration to what is
      # published. It may carry `name`, for an integration whose
      # configurations are known by a name other than the name they are
      # declared under: a function of `{ name, manifest }`, the name
      # the configuration is exported under and its manifest,
      # returning `value`, the name to publish it under, and
      # optionally `description`, a sentence saying what it did. It may
      # carry `single`, for an output that holds the configuration
      # named for that output, and `bySystem`, for an output keyed by the
      # system of each evaluation result first (`packages.<system>.<name>`). It
      # may carry `only`, a function of the manifest that says whether
      # the configuration is published there at all; a configuration it
      # leaves out is still exported to its parent.
      # `exportsTo` may also be a list of such exports, for an
      # integration whose configurations are published in more than
      # one output. It is recorded on the manifest, with
      # `exportsToPosition`, the file and line number where the integration
      # wrote it, and applied where the configuration is exported
      # (`entriesOf`). Null for a configuration that is not published
      # under a name.
      #
      # `activation` is given by an integration whose configurations
      # are activated on a computer or for a user: NixOS, nix-darwin and
      # system-manager configurations, home-manager configurations, hjem
      # configurations. It holds
      # functions of a manifest of the configuration. `identity`
      # returns the store path that names what the activation applies,
      # computed from the result of the childless evaluation, or null
      # where there is none. `standsAlone`, when true, says the
      # configuration is applied by itself, as a NixOS configuration is
      # activated on the computer it describes, so that it checks no
      # configuration above it. `marker` returns the path of the file the activation
      # writes that identity into, as shell text, which may name
      # variables such as `$HOME`. It is recorded on the manifest. A
      # configuration with an activation that is nested in another
      # configuration with an activation checks the marker of the
      # nearest such configuration above it when it is activated (`driftCheckOf`). `profileAdapter`, where an
      # integration gives it, is a function of a full manifest of the
      # configuration that returns the Nix profiles of the
      # configuration as data: `activate`, the program that activates
      # it, and `profiles`, by name, each with its `path`, the store
      # path it `holds` once the configuration is applied, and `setBy`,
      # what sets it. The home-manager integration gives one. Null for
      # a configuration that is not activated.
      #
      # `selection` is `{ class; args; }`, the class of the configuration
      # and the arguments the configuration was constructed with, from
      # which the manifest records how the configuration selected its
      # modules as `moduleImports` (`selectionAccountOf`), and which
      # arguments it handed to the evaluator as it gave them as
      # `evaluatorArgs` (`evaluatorArgsAccountOf`). Null for a
      # configuration whose modules are not selected from a class. It
      # may carry `integration`, the integration whose registered
      # configurations the configuration takes its file from by its name
      # (`configModuleOf`), for an integration that makes configurations
      # of another's type: nixos-minimal makes configurations of the type
      # `nixos` from configs/nixos-minimal. It defaults to `type`. The
      # manifest records it as `configGroup` where the configuration is
      # given no `configModule`, and null where it is given one, so the
      # configurations nested in it know which registered file it took
      # by its name.
      #
      # What the modules give the child configurations is read from
      # `caisson.forChildren` and `caisson.forNearestChildren`
      # (`additionsOf`).
      #
      # `checks` is a function that returns the default checks of the
      # integration for an evaluation result that has a system, by
      # name. caisson calls it with
      # `{ outputs, system, pkgs, pkgSets, name, root }`: `outputs` are
      # the outputs of the evaluation result as its manifest holds them,
      # `system` is the system of the evaluation result, `pkgSets` are
      # the package sets for that system by the name of the package
      # config, `pkgs` is the set the selection of the configuration
      # picks of them, `name` is the name of the configuration (at a
      # caisson top, the `name` of `mkLib`, null where `mkLib` is given
      # none), and `root` is the root of the caisson top
      # (`mkLib`'s `root`), null where it has none. The names of the
      # checks it returns are read from `system`, `name`, and `root`, or
      # from names the modules of the configuration declare, such as
      # the packages of a flake. A configuration whose package set or
      # ecosystem source fails then fails the derivations of its
      # checks, and the `checks` output that lists them evaluates.
      # Each check it returns is
      # `{ derivation; category; description; }`: `derivation` is the
      # derivation of the check for that system, `category` is the name
      # of a category of checks, and `description` is a sentence saying
      # what the check checks. The nixos integration declares the check
      # `toplevel` with
      # `checks = { outputs, ... }: { toplevel = { derivation = outputs.toplevel; … }; }`.
      # A configuration annotates a default check, or turns it off,
      # with the entry of the same name in `caisson.checks`. An
      # evaluation result that has no system carries no default checks.
      #
      # An evaluation result that has no check enabled for a system
      # carries the check `evaluation` for that system
      # (`evaluationCheckFor`), so that one of its checks fails where
      # it misspells an option, fails an assertion, or is refused. An
      # evaluation result that has no system carries it for each
      # system in force where the configuration is declared. So does a
      # configuration that declares its checks under `perSystem`, for
      # each such system that its children are not evaluated for.
      #
      # The record writes two code positions for a default check: the
      # position where the integration passes `checks`, and the
      # position of the definition in the parent that declares the
      # configuration, the line of
      # `caisson.children.nixos.nas-1 = …` for the NixOS
      # configuration `nas-1`. A caisson top has no parent
      # configuration, so its default checks carry the first position
      # alone. Each configuration records in `childrenCode` the
      # positions of the definitions that declare its child
      # configurations, by integration and then name. A configuration
      # gets its position there, in the result of the childless
      # evaluation of its parent.
      #
      # A caisson top also carries the check `registries`
      # (`registriesCheckOf`), which reads `registryEntries`, the
      # record of the registry entries each evaluation result
      # evaluated (`registryEntriesOf`).
      # `checkCategories` are the categories of checks the integration
      # declares, by name, each `{ description; volatile ? false; }`,
      # for the categories its default checks name beyond those caisson
      # declares (`caisson.checkCategories`).
      #
      # The manifest records the checks of the configuration in
      # `checks`, by system and then name (`checksOfConfiguration`):
      # the default checks of the integration and the checks the modules
      # of the configuration declare, each with its `derivation`,
      # `category`, `description`, `enable`, `refusal` and `code`. It records the
      # categories of checks the integration and the modules declare in
      # `checkCategories`, and the stages the modules declare in
      # `checkStages`. The checks of the configuration and of the
      # configurations nested in it are gathered into `checks` of
      # its outputs (`checksOf`).
      #
      # `dependencies` are pinned dependencies the configuration adds to
      # the dependencies of its parent configuration, in
      # the shape a pin reader returns them. The flake-parts integration
      # passes them from the `dependencies` argument of its
      # `mkConfiguration`, and an integration that passes none leaves
      # the argument out. The manifest of a configuration given the
      # argument records `dependencies` and `shadowedDependencies`
      # (`dependencyRecordOf`). Whether the argument is given decides
      # the fields of the manifest, and its value is read when those
      # fields are read, so a configuration whose manifest nothing reads
      # reads no pin file.
      #
      # `system` is the system a configuration that is not evaluated
      # per system is evaluated for, null for none. caisson-core records
      # it as the `system` of the manifest, and the per-system
      # configurations nested in the configuration are evaluated for it.
      mkModuleConfiguration =
        args@{
          type,
          perSystem ? false,
          system ? null,
          defaultPkgs ? null,
          exportsTo ? null,
          activation ? null,
          selection ? null,
          checks ? _: { },
          checkCategories ? { },
          dependencies ? null,
          evaluate,
        }:
        let
          # Where the integration writes its default checks and its
          # categories, for the `code` of each in the record.
          codeOfArgument =
            name:
            let
              position = positionOf (builtins.unsafeGetAttrPos name args);
            in
            if position == null then [ ] else [ position ];
          defaultChecksCode = codeOfArgument "checks";
          declaredCategories = builtins.mapAttrs (_: category: {
            inherit (category) description;
            volatile = category.volatile or false;
            code = codeOfArgument "checkCategories";
          }) checkCategories;
        in
        final.caisson-core.mkConfiguration {
          inherit type perSystem system;
          # The class of the configuration, where the additions for the
          # nearest children of that class connect.
          class = if selection == null then null else selection.class;
          recordFromEvaluation = [
            "checkCategories"
            "checks"
            "checkStages"
            "childrenCode"
            "ecosystems"
            "namespaces"
            "pkgSet"
            "registryEntries"
          ]
          ++ (if selection == null then [ ] else [ "moduleImports" ])
          ++ (
            if args ? dependencies then
              [
                "dependencies"
                "shadowedDependencies"
              ]
            else
              [ ]
          );
          record =
            (if defaultPkgs == null then { } else { inherit defaultPkgs; })
            // (
              if exportsTo == null then
                { }
              else
                {
                  inherit exportsTo;
                  exportsToPosition = positionOf (builtins.unsafeGetAttrPos "exportsTo" args);
                }
            )
            // (if activation == null then { } else { inherit activation; })
            # Which arguments the configuration handed to the evaluator
            # as it gave them, and where.
            // (
              if selection == null then
                { }
              else
                {
                  evaluatorArgs = evaluatorArgsAccountOf selection.args;
                  configGroup =
                    if (selection.args.configModule or null) == null then selection.integration or type else null;
                }
            );
          # caisson-core hands `crossChildFull` to an `evaluate` that
          # names it, so this one names it and passes it on to the
          # integration's `evaluate` where that names it too.
          evaluate =
            {
              lib,
              manifest,
              crossChildFull ? null,
            }@given:
            let
              # What the integration evaluates. A source the
              # configuration reads that caisson refuses
              # (`ecosystemSrcRefusalOf`), carried as the `refusal` of
              # the account of that source, refuses the configuration
              # whole: it is read from `standIn`, an evaluation of the
              # options of caisson alone, so it has no child
              # configurations and no exports, and its value, its
              # outputs and its checks fail with the refusal. The
              # configurations beside it and above it evaluate. An
              # evaluator read from the source cannot evaluate the
              # options of caisson at all, and the modules of the child
              # configurations of another may be read from the source,
              # so the configuration is the unit the refusal confines.
              # The stand-in declares `caisson.checks`, which the checks
              # of every configuration are read from where the
              # integration returns no `checkDeclarations`, so the
              # default checks of the integration are published under
              # their names and fail with the refusal.
              ofIntegration = evaluate (
                if builtins.functionArgs evaluate ? crossChildFull then
                  given
                else
                  builtins.removeAttrs given [ "crossChildFull" ]
              );
              evaluatedEcosystems = ofIntegration.ecosystems or { };
              refusals = builtins.concatMap (
                account:
                let
                  # A missing source throws where it is read, as it
                  # does without the check.
                  read = builtins.tryEval (account.refusal or null);
                in
                if read.success && read.value != null then [ read.value ] else [ ]
              ) (builtins.attrValues evaluatedEcosystems);
              refused = refusals != [ ];
              refusal = builtins.head refusals;
              standIn =
                let
                  evaluation = given.lib.evalModules {
                    class = if selection == null then null else selection.class;
                    specialArgs.lib = given.lib;
                    modules = [
                      closure-lib.caisson.modules.generic.caisson
                      closure-lib.caisson.modules.generic.top-level-checks
                      uncheckedModule
                    ];
                  };
                in
                {
                  value = throw refusal;
                  inherit (evaluation) config options;
                  graph = null;
                  outputs =
                    let
                      names = builtins.tryEval (builtins.attrNames (ofIntegration.outputs or { }));
                    in
                    final.genAttrs (if names.success then names.value else [ ]) (_: null);
                  ecosystems = evaluatedEcosystems;
                };
              evaluated = if refused then standIn else ofIntegration;
              config = evaluated.config or evaluated.value.config;
              options =
                evaluated.options
                  or (if builtins.isAttrs evaluated.value then evaluated.value.options or { } else { });
              # The options under `caisson`, which every configuration
              # declares through the framework module of its class. An
              # integration whose evaluator keeps the options to itself
              # returns them as `options`, and one that returns none of
              # them is refused: caisson reads the checks, categories,
              # stages, children and additions of the configuration
              # from them.
              caissonOptions =
                options.caisson or (throw ''
                  caisson: the ${type} integration returns no options under `caisson` from its
                  `evaluate`, so caisson cannot read ${what}: its checks, check
                  categories, check stages, child configurations, and what it adds to
                  them. Return the evaluated options as `options`, with `caisson` among them.
                '');
              # The options as the readers of the options under
              # `caisson` take them.
              withCaissonOptions = {
                caisson = caissonOptions;
              };

              outputs =
                (
                  if refused then
                    builtins.mapAttrs (_: _: throw refusal) (evaluated.outputs or { })
                  else
                    evaluated.outputs or { }
                )
                // {
                  exports = config.caisson.exports;
                  checks = checksOf given.manifest;
                };

              what = "the ${type} configuration ${
                if given.manifest ? name then "`${toString given.manifest.name}`" else "at the caisson top"
              }";

              # The configuration that declares this configuration: the
              # parent, or, for an evaluation result of a configuration
              # evaluated per system, the parent of its system. Null for
              # a caisson top, whose parent is the manifest of the lib.
              declaring =
                let
                  parent = given.manifest.parent or null;
                  above = if (parent.type or null) == "system" then parent.parent or null else parent;
                in
                if above == null || (above.type or "lib") == "lib" then null else above;

              # The positions of the definitions in the parent
              # configuration that declare this configuration, as the
              # parent records them in `childrenCode`.
              declaringCode =
                let
                  recorded = if declaring == null then null else declaring.childrenCode or null;
                in
                if recorded == null || !(given.manifest ? name) then
                  [ ]
                else
                  (recorded.${type} or { }).${toString given.manifest.name} or [ ];

              # The check `evaluation` of the configuration for a
              # system, by name, which a configuration declares for a
              # system where no other check of it for that system is
              # enabled, so that one of its checks fails where its
              # evaluation does (`confirm`). Its category is `eval`, and
              # its derivation builds nothing. The derivation runs
              # `/bin/sh`, so it needs no package set.
              evaluationCheckFor =
                system:
                let
                  declared = {
                    evaluation = {
                      derivation = builtins.derivation {
                        name = "evaluation";
                        inherit system;
                        builder = "/bin/sh";
                        args = [
                          "-c"
                          "echo pass > $out"
                        ];
                      };
                      category = "eval";
                      description = "the configuration defines no option that does not exist, its assertions hold, and caisson refuses none of its arguments";
                      # The position of the attribute `evaluation` in
                      # this file, and the position of the definition
                      # that declares the configuration.
                      code =
                        (
                          let
                            position = positionOf (builtins.unsafeGetAttrPos "evaluation" declared);
                          in
                          if position == null then [ ] else [ position ]
                        )
                        ++ declaringCode;
                    };
                  };
                in
                declared;

              # The checks of the configuration for a system, from the
              # declarations of its modules: the default checks of the
              # integration for that system, the check `registries` at a
              # caisson top, the checks the modules declare, and, where
              # none of those is enabled, the check `evaluation`. caisson
              # calls `checks` with the outputs, the system, the package
              # sets for that system, by the name of the package config,
              # as `pkgSets`, the set the selection of the configuration
              # picks of them as `pkgs`, the name of the configuration as
              # `name`, and the root of the caisson top as `root`.
              checksFor =
                system:
                let
                  messages = {
                    context = "caisson.checks";
                    what = "the checks of ${what} for ${system}";
                  };
                  pkgSets = pkgSetsForSystem messages given.manifest system;
                  pkgs = pkgSetOf messages given.manifest pkgSets;
                  ofIntegration =
                    builtins.mapAttrs
                      (
                        _: check:
                        check
                        // {
                          code = defaultChecksCode ++ declaringCode;
                        }
                      )
                      (checks {
                        inherit
                          outputs
                          system
                          pkgs
                          pkgSets
                          ;
                        name = given.manifest.name or null;
                        root = given.manifest.root or null;
                      });
                in
                listChecks system (ofTopFor system // ofIntegration);

              # The check `registries` for a system at a caisson top, by
              # name, and nothing in a configuration nested in it.
              ofTopFor =
                system:
                if declaring == null then
                  registriesCheckOf {
                    inherit system;
                    inherit (given) manifest;
                  }
                else
                  { };

              # The checks of the configuration for a system, from the
              # default checks `defaults` and the declarations of its
              # modules, with the check `evaluation` where none of those
              # is enabled.
              listChecks =
                system: defaults: declarations:
                let
                  listedWith =
                    defaults:
                    checksOfConfiguration {
                      inherit
                        what
                        type
                        system
                        defaults
                        ;
                    } declarations;
                  withoutEvaluation = listedWith defaults;
                  # The checks of the configuration, with the check
                  # `evaluation` (`evaluationCheckFor`) where no other
                  # check of the configuration for the system is
                  # enabled, whether the integration or the modules
                  # declare it. Whether one is enabled is read from the
                  # names and the `enable` of the checks.
                  listed =
                    if
                      builtins.any (name: withoutEvaluation.${name}.enable) (
                        builtins.attrNames (builtins.removeAttrs withoutEvaluation [ "evaluation" ])
                      )
                    then
                      withoutEvaluation
                    else
                      listedWith (defaults // evaluationCheckFor system);
                  # `value`, after the `refusal` of each check with
                  # `enable = false` is read, so the refusal of an entry
                  # that is turned off fails every check of the
                  # configuration.
                  offConfirm =
                    value:
                    builtins.foldl' (
                      returned: check: if check.enable then returned else builtins.seq check.refusal returned
                    ) value (builtins.attrValues listed);
                in
                builtins.mapAttrs (
                  _: check: check // { derivation = confirmChecks (offConfirm check.derivation); }
                ) listed;

              # Returns its argument where the configuration passes its
              # check and its assertions (`confirm` of `evaluate`). An
              # integration whose `value` is a module evaluation it
              # reads with the check on may return no `confirm`: the
              # check of that evaluation and its assertions decide.
              confirm =
                if refused then
                  _: throw refusal
                else if evaluated ? confirm then
                  evaluated.confirm
                else if (evaluated.value._type or null) == "configuration" then
                  value: builtins.seq evaluated.value._module (assertionsConfirm evaluated.value value)
                else
                  throw ''
                    caisson: the ${type} integration returns no `confirm` from its `evaluate`, and
                    its `value` is not a module evaluation, so the checks of ${what}
                    cannot fail where the configuration fails. Return `confirm` of
                    `lib.caisson.integrations.deferOptionCheck`.
                  '';

              # `confirm`, after every field of the declarations of checks
              # is read (`declarationsConfirm`) and the errors of the
              # categories (`categoriesHere`) that are `unreadable` are
              # raised. The derivation of every check of the
              # configuration passes through it, so an entry of
              # `caisson.checks` or of `caisson.checkCategories` that the
              # module system refuses, or a field of an entry of
              # `caisson.checks` that fails when it is read, fails every
              # check of the configuration, as a definition of an option
              # that does not exist does.
              confirmChecks =
                value:
                confirm (
                  builtins.foldl' (returned: declarations: declarationsConfirm declarations returned)
                    (
                      if declaring == null then
                        value
                      else
                        builtins.foldl' (
                          returned: category:
                          if category.unreadable or false then builtins.seq category.description returned else returned
                        ) value (builtins.attrValues categoriesHere)
                    )
                    (
                      if evaluated ? checkDeclarations then
                        builtins.attrValues evaluated.checkDeclarations
                      else
                        [ declaredHere ]
                    )
                );

              # The system of this evaluation result: the system it is
              # evaluated for, or, for a configuration nested in an
              # evaluation result that has a system, the system of the
              # nearest such evaluation result above it. A disko
              # configuration nested in a NixOS configuration
              # evaluated for aarch64-linux has the system aarch64-linux.
              # Null where neither has a system.
              system =
                let
                  above = builtins.filter (ancestor: ancestor ? system) (given.manifest.ancestors or [ ]);
                in
                if given.manifest ? system then
                  given.manifest.system
                else if above == [ ] then
                  null
                else
                  (last above).system;

              declaredHere = checkDeclarationsOf {
                option = caissonOptions.checks;
                value = config.caisson.checks;
              };

              # The checks of a system on which the configuration
              # declares no check: the check `registries` at a caisson
              # top, and the check `evaluation` elsewhere.
              undeclaredChecksFor = system: listChecks system (ofTopFor system) { };

              # The declarations of `caisson.checks` of an evaluation
              # result that has no system. An entry with a `derivation`
              # or a `top` is listed under its name, with no `top`, and
              # is refused where its `derivation`, its `category`, or its
              # `refusal` is read. An entry with neither annotates a
              # check, as it does in a configuration that has a system.
              withoutSystemDeclarations = builtins.mapAttrs (
                name: declaration:
                let
                  message = ''
                    caisson: `caisson.checks.${name}` of ${what}, defined at ${showCode declaration.code},
                    declares a check, and the evaluation result of the configuration has no
                    system: it is not evaluated for a system, and no configuration above it
                    is. Declare the check in a configuration evaluated for a system, such as
                    a NixOS configuration, or under `perSystem` of a structural or flake-parts
                    configuration. An entry with neither a `derivation` nor a `top` annotates
                    the check `evaluation` of the configuration.
                  '';
                in
                declaration
                // {
                  top = null;
                  derivation =
                    if (declaration.top or null) != null || declaration.derivation != null then throw message else null;
                }
              ) declaredHere;

              # The systems in force where the configuration is
              # declared, none where the manifest records them as null.
              declaredSystems =
                let
                  systems = given.manifest.systems or null;
                in
                if systems == null then [ ] else systems;

              # The flake-parts and structural integrations return the
              # declarations of each system as `checkDeclarations`, read
              # from `perSystem` for each system of the children of the
              # configuration. Such a configuration declares the check
              # `evaluation` for each system in force where it is
              # declared that is not among them, where `perSystem`
              # declares nothing. In any other configuration the modules
              # declare the checks in `caisson.checks`, for the system of
              # the evaluation result. An evaluation result that has no
              # system declares the check `evaluation` for each system in
              # force where the configuration is declared, and its
              # `caisson.checks` annotate that check on each of those
              # systems (`withoutSystemDeclarations`).
              recordedChecks =
                if evaluated ? checkDeclarations then
                  builtins.mapAttrs checksFor evaluated.checkDeclarations
                  // genAttrs (builtins.filter (
                    system: !(evaluated.checkDeclarations ? ${system})
                  ) declaredSystems) undeclaredChecksFor
                else if system != null then
                  { ${system} = checksFor system declaredHere; }
                else
                  genAttrs declaredSystems (system: listChecks system (ofTopFor system) withoutSystemDeclarations);

              # The positions of the definitions that declare the child
              # configurations of this configuration, by integration
              # and then name (`childrenCodeOf`).
              recordedChildrenCode = childrenCodeOf withCaissonOptions;

              # The registry entries this evaluation result evaluated,
              # with the `caisson` options they define
              # (`registryEntriesOf`). An evaluator that returns no import
              # graph of its modules gives no record of them.
              recordedRegistryEntries =
                let
                  graph =
                    evaluated.graph
                      or (if builtins.isAttrs evaluated.value then evaluated.value.graph or null else null);
                in
                if graph == null then
                  { }
                else
                  registryEntriesOf {
                    inherit graph;
                    options = withCaissonOptions;
                    inherit (given) lib;
                  };

              # The categories the modules declare, by name. In a
              # configuration nested in the caisson top, an entry whose
              # `description` or `volatile` the module system refuses
              # to read, such as an entry that defines a field that does
              # not exist, has `unreadable` set, and its `description`
              # and `volatile` fail with that error (`categoriesUnion`).
              # In a caisson top, such an entry fails each check of its
              # category.
              categoriesHere = builtins.mapAttrs (
                name: category:
                let
                  code = definitionCodeOf caissonOptions.checkCategories name;
                  listed = builtins.seq category.description (builtins.seq category.volatile null);
                in
                if declaring == null || (builtins.tryEval listed).success then
                  {
                    inherit (category) description volatile;
                    inherit code;
                  }
                else
                  {
                    description = listed;
                    volatile = listed;
                    unreadable = true;
                    inherit code;
                  }
              ) config.caisson.checkCategories;

              # The categories that the test caisson tops of the enabled
              # entries of `caisson.checks` with a `top` declare, each
              # set of them as its `caisson.manifest.checkCategories`
              # records it. A test caisson top whose manifest records no
              # categories, or whose manifest throws when it is read,
              # declares none here.
              categoriesOfTops =
                let
                  declarationSets =
                    if evaluated ? checkDeclarations then
                      builtins.attrValues evaluated.checkDeclarations
                    else
                      [ declaredHere ];
                  ofTop =
                    top:
                    let
                      categories =
                        let
                          manifest = (top.caisson or { }).manifest or null;
                        in
                        if builtins.isAttrs manifest then manifest.checkCategories or null else null;
                      read = builtins.tryEval (builtins.isAttrs categories);
                    in
                    if read.success && read.value then
                      builtins.mapAttrs (_: category: {
                        inherit (category) description volatile;
                        code = category.code or [ ];
                      }) categories
                    else
                      { };
                in
                builtins.concatMap (
                  declarations:
                  builtins.map (declaration: ofTop declaration.top) (
                    builtins.filter (declaration: declaration.top != null && declaration.enable) (
                      builtins.attrValues declarations
                    )
                  )
                ) declarationSets;

              recordedCategories = categoriesUnion (
                [
                  declaredCategories
                  categoriesHere
                ]
                ++ categoriesOfTops
              );

              recordedStages = builtins.mapAttrs (name: stage: {
                inherit (stage) description select;
                code = definitionCodeOf caissonOptions.checkStages name;
              }) config.caisson.checkStages;
            in
            {
              value = if refused then throw refusal else evaluated.value;
              inherit outputs;
              children =
                evaluated.children or (given.lib.caisson.integrations.childrenOf {
                  options = withCaissonOptions;
                  inherit config;
                });
              # What the modules give the child configurations
              # (`caisson.forChildren`).
              forChildren = {
                extraDefaultModuleImports = additionsOf caissonOptions.forChildren config.caisson.forChildren;
                defaultPkgs = config.caisson.forChildren.defaultPkgs;
                systems = config.caisson.forChildren.systems;
                inherit (config.caisson.forChildren) unsafeCrossChildReferences;
              };
              # What the modules give the nearest nested configurations
              # of a class (`caisson.forNearestChildren`).
              forNearestChildren = {
                extraDefaultModuleImports = additionsOf caissonOptions.forNearestChildren config.caisson.forNearestChildren;
                inherit (config.caisson.forNearestChildren) unsafeCrossChildReferences;
              };
              # What the modules give the direct child configurations
              # of a class (`caisson.forDirectChildren`).
              forDirectChildren = {
                extraDefaultModuleImports = additionsOf caissonOptions.forDirectChildren config.caisson.forDirectChildren;
                inherit (config.caisson.forDirectChildren) unsafeCrossChildReferences;
              };
              # What the evaluator received, as `declaration` events:
              # the integration's `evaluate` returns `modules`, the list
              # it handed the evaluator, with an `ecosystemUnit` where
              # the module list of the ecosystem is. An evaluator that
              # evaluates modules it was handed inside a module of the
              # configuration records those modules as `events` beside
              # them: the nixos-test integration records the modules of
              # each node of a test, which the test framework evaluates.
              events =
                declarationEventsOf {
                  inherit (given) lib;
                  modules = evaluated.modules or [ ];
                }
                ++ (evaluated.events or [ ]);
              record = {
                # The checks of the configuration, by system and then
                # name, the categories of checks and the stages it
                # declares.
                checks = recordedChecks;
                checkCategories = recordedCategories;
                checkStages = recordedStages;
                # Where the child configurations are declared,
                # and the registry entries the evaluation result
                # evaluated.
                childrenCode = recordedChildrenCode;
                registryEntries = recordedRegistryEntries;
                # Where each part of the stack the configuration used came
                # from (`ecosystemAccountOf`): the library of the lib it
                # runs on, and each ecosystem the integration resolved,
                # which its `evaluate` returns as `ecosystems`.
                ecosystems = {
                  nixpkgs-lib = ecosystemAccountOf {
                    name = "nixpkgs-lib";
                    context = "the nixpkgs-lib entry";
                  } { manifest = given.lib.caisson-core.libManifest or { }; };
                }
                // builtins.mapAttrs (_: account: builtins.removeAttrs account [ "refusal" ]) evaluatedEcosystems;
                # The names of the namespaces of the lib the configuration
                # runs on (`namespacesOf`).
                namespaces = namespacesOf given.lib;
              }
              # Which package config the configuration runs on and the
              # configuration that selected it (`pkgSetAccountOf`). A
              # configuration evaluated once for every system runs on
              # no single set, so it records the level alone.
              // {
                pkgSet =
                  pkgSetAccountOf
                    {
                      own = defaultPkgs != null;
                      inherit perSystem what;
                    }
                    given.manifest
                    (
                      pkgSetsForSystem {
                        context = "the pkgSet record";
                        what = "the configuration";
                      } given.manifest given.manifest.system
                    );
              }
              # How the configuration selected its modules.
              // (
                if selection == null then
                  { }
                else
                  { moduleImports = selectionAccountOf selection { inherit lib manifest; }; }
              )
              # The dependencies the configuration and its child
              # configurations at any depth are evaluated with.
              // (
                if args ? dependencies then
                  dependencyRecordOf {
                    inherit what dependencies;
                    inherit (given) manifest;
                  }
                else
                  { }
              );
            }
            # The args of a deferred configuration and the program that
            # finds them, where the integration's `evaluate` returns
            # them.
            // (if ofIntegration ? argsNeeded then { inherit (ofIntegration) argsNeeded; } else { })
            // (if ofIntegration ? discoverArgs then { inherit (ofIntegration) discoverArgs; } else { });
        };

      # The body of both entry points, from the caisson arguments a
      # pattern admitted: `compose` takes them and returns an attrset
      # holding `ecosystemArgs`, the evaluator's call as composed,
      # beside whatever `evaluate` needs; `evaluate` takes that attrset
      # and the call to make. `ecosystemArgs`, which only the pattern
      # of the `WithEcosystemArgs` variant admits, is merged over the composed call verbatim,
      # last.
      mkEvaluation =
        { compose, evaluate }:
        args:
        let
          composed = compose args;
        in
        evaluate composed (composed.ecosystemArgs // (args.ecosystemArgs or { }));

      # The `mkTopConfiguration` of an integration: it takes the
      # arguments of `mkConfiguration`, finalizes the configuration
      # with no parent, and applies `top` to the manifest. It has the
      # argument pattern of `mkConfiguration`, so a reader of
      # `builtins.functionArgs` sees the same arguments.
      topConfiguration =
        top: mkConfiguration:
        setFunctionArgs (args: top (final.caisson-core.finalizeTop (mkConfiguration args))) (
          functionArgs mkConfiguration
        );

      # The class a module states it belongs to, or null where it
      # states none. A module states its class in one of two ways. A
      # module with `_class` states it as the module system reads it,
      # and a registered configuration (`lib.caisson.configs.<integration>.<name>`)
      # has the class of its integration as its `_class` (`keyedConfigs`
      # in lib-overlays/framework). A module read from the registry
      # (`lib.caisson.modules.<class>.<name>`) carries the class in its
      # key, `modules.<class>.<name>@<project>` (`keyedModules` in
      # lib-overlays/framework). A module registered in the class
      # generic states no class, since a module of any class may import
      # it. A function or a path states no class, because reading one
      # would call the function or import the file.
      classOfModule =
        module:
        let
          key = module.key or null;
          registered =
            if builtins.isString key then
              builtins.match "(registered\\.)?modules\\.([^.]+)\\..*@.*" key
            else
              null;
        in
        if !builtins.isAttrs module then
          null
        else if (module._class or null) != null then
          module._class
        else if registered != null && builtins.elemAt registered 1 != "generic" then
          builtins.elemAt registered 1
        else
          null;

      # The option type of a module of the class `class`: the
      # `deferredModule` type of nixpkgs, which refuses a definition
      # whose module states another class (`classOfModule`). A module
      # that states no class is taken as it is, and the module
      # evaluation it is imported into checks what it declares.
      moduleTypeOf =
        lib: class:
        let
          checked =
            loc: def:
            let
              stated = classOfModule def.value;
            in
            if stated == null || stated == class then
              def
            else
              throw ''
                The definition of `${lib.showOption loc}` in ${showDefinitionFile def.file} is a module of
                the class `${stated}`, and the option takes a module of the class `${class}`.
              '';
          # The module system rebuilds the type of an option from the
          # type it is declared with: `substSubModules` when it adds the
          # modules of the declaration, `typeMerge` when the option is
          # declared twice. Each rebuilt type checks the class again.
          classChecked =
            base:
            base
            // {
              description = "module of the class `${class}`";
              # Each definition is checked when the option is merged,
              # before the merged module is imported anywhere.
              merge =
                loc: defs:
                let
                  checkedDefs = map (checked loc) defs;
                  allChecked = builtins.foldl' (forced: def: builtins.seq def forced) null checkedDefs;
                in
                builtins.seq allChecked (base.merge loc checkedDefs);
              substSubModules = modules: classChecked (base.substSubModules modules);
              typeMerge =
                functor:
                let
                  merged = base.typeMerge functor;
                in
                if merged == null then null else classChecked merged;
            };
        in
        classChecked lib.types.deferredModule;

      # The integration a plain function of `{ name, parent }` belongs
      # to, read from what finalizing it returned: the type of the
      # manifest, of the evaluations of a configuration evaluated per
      # system, or of the no evaluations such a configuration returns
      # where no system is in force (`caisson-core.isNoEvaluations`),
      # which hold its integration without evaluating any system. Null
      # where what it returned holds none.
      typeOfFinalized =
        finalized:
        if !builtins.isAttrs finalized then
          null
        else if
          isManifest finalized
          || final.caisson-core.isDeferred finalized
          || final.caisson-core.isNoEvaluations finalized
        then
          finalized.type
        else if finalized == { } then
          null
        else
          (builtins.head (builtins.attrValues finalized)).type or null;

      # The option type of a configuration of the integration
      # `integration`: what `lib.caisson.<integration>.mkConfiguration`
      # returns, called as a function of exactly `{ name, parent }`, or
      # a deferred configuration (`caisson-core.mkDeferredConfiguration`).
      # A configuration of another integration is refused when it is
      # finalized, with the option and the file that define it. A
      # configuration holds its integration as `type` before it is
      # finalized, so the type reads it there whatever systems are in
      # force, as it reads the type a deferred configuration states.
      # A plain function of `{ name, parent }` holds no `type`, so the
      # type reads its integration from what finalizing it returns
      # (`typeOfFinalized`), which holds the integration whatever
      # systems are in force.
      configurationTypeOf =
        lib: integration:
        let
          isConfiguration =
            value:
            (builtins.isFunction value || (builtins.isAttrs value && value ? __functor))
            &&
              functionArgs value == {
                name = false;
                parent = false;
              };
          refusal =
            loc: def: declared:
            let
              defined = ''
                `${lib.showOption loc}` in ${showDefinitionFile def.file}
                is defined with a ${declared} configuration, and the option takes a
                ${integration} configuration.'';
            in
            if (lib.caisson.${declared} or { }) ? configurationsModule then
              ''
                ${defined} Declare it under `caisson.children.${declared}`.
              ''
            else
              ''
                ${defined} No integration of this library declares
                `caisson.children.${declared}`, so a ${declared} configuration
                cannot be nested in another configuration.
              '';
          checked =
            loc: def:
            let
              child = def.value;
            in
            def
            // {
              value =
                if isConfiguration child && child ? type then
                  if child.type == integration then child else throw (refusal loc def child.type)
                else if isConfiguration child then
                  { name, parent }:
                  let
                    finalized = child { inherit name parent; };
                    declared = typeOfFinalized finalized;
                  in
                  if declared == null || declared == integration then finalized else throw (refusal loc def declared)
                else if child.type == integration then
                  child
                else
                  throw (refusal loc def child.type);
            };
        in
        lib.mkOptionType {
          name = "caissonConfiguration";
          description = "${integration} configuration (what `lib.caisson.${integration}.mkConfiguration` returns)";
          descriptionClass = "noun";
          check = value: isConfiguration value || final.caisson-core.isDeferredConfiguration value;
          merge = loc: defs: lib.mergeOneOption loc (map (checked loc) defs);
        };

      # The option types of the integration `name`, whose modules are of
      # the class `class`, built on the library of nixpkgs in `lib`:
      # `module` (`moduleTypeOf`) and `configuration`
      # (`configurationTypeOf`). `mkIntegration` publishes them as
      # `lib.caisson.<name>.types`, built on the library the
      # integration is composed into.
      typesOf =
        lib:
        { name, class }:
        {
          module = moduleTypeOf lib class;
          configuration = configurationTypeOf lib name;
        };

      # An integration that owns a module class, declared. The
      # declaration carries the entry points as pattern functions,
      # `mkConfiguration` and its `WithEcosystemArgs` variant, and the
      # result holds `namespace`, the value of `lib.caisson.<name>`: the
      # entry points, the class, the registration form `mkModule` bound to the
      # class, the option types `types` (`typesOf`) built from the
      # name and the class, `configurationsModule`, and whatever
      # `extra` adds beside them (variants, and the composition an alt
      # over the class reads). The overlay file writes the namespace under its key,
      # since the output attribute names of an overlay must not depend
      # on `final`:
      #
      #   overlay = final: prev:
      #     let integration = final.caisson.integrations.mkIntegration { ... }; in
      #     { caisson = (prev.caisson or { }) // { nixos = integration.namespace; }; };
      mkIntegration =
        {
          name,
          class,
          mkConfiguration,
          mkConfigurationWithEcosystemArgs,
          # What a configuration of this integration that has no parent
          # returns, as a function of its finalized manifest. When
          # given, the integration has a `mkTopConfiguration`: it takes
          # the arguments of `mkConfiguration`, finalizes the
          # configuration with no parent, and applies this function to
          # the manifest. An integration whose configurations are always
          # children of other configurations gives none.
          top ? null,
          extra ? { },
        }:
        let
          mkModule = final.caisson-core.mkModule class;

          mkTopConfiguration = topConfiguration top mkConfiguration;

          # A configuration for every configuration registered for the
          # integration (`configs/<integration>/<name>`), by its name, each as
          # `mkConfiguration` builds it without `configModule`. The
          # arguments apply to all of them; a flake that wants only some,
          # or a configuration that differs, declares them with
          # `mkConfiguration`.
          # It exists for an integration whose `mkConfiguration` takes
          # `configModule` as optional, which is the mark that it finds
          # the module registered under the configuration's name.
          findsModuleByName = (functionArgs mkConfiguration).configModule or false;
          mkConfigurations = setFunctionArgs (
            args:
            if args ? configModule then
              throw ''
                lib.caisson.${name}.mkConfigurations gives every configuration the
                module registered under its name; pass `configModule` to
                lib.caisson.${name}.mkConfiguration for a configuration that takes
                another.
              ''
            else
              builtins.mapAttrs (_: _: mkConfiguration args) (final.caisson.configs.${name} or { })
          ) (builtins.removeAttrs (functionArgs mkConfiguration) [ "configModule" ]);
        in
        {
          namespace = {
            inherit
              mkConfiguration
              mkConfigurationWithEcosystemArgs
              mkModule
              # The class of the modules of its configurations, which
              # the registry of configurations states as the `_class` of
              # each configuration registered for the integration.
              class
              ;
            types = typesOf final { inherit name class; };
            configurationsModule = configurationsModuleOf name;
          }
          // (if findsModuleByName then { inherit mkConfigurations; } else { })
          // (if top == null then { } else { inherit mkTopConfiguration; })
          // extra;
        };

      # The module of the integration `name` that lets a configuration
      # declare child configurations of that integration. It declares
      # `caisson.children.<name>`, which takes what
      # `lib.caisson.<name>.mkConfiguration` returns and holds the
      # finished manifest, `caisson.exported.<name>`, which selects
      # those that it exports to its parent, and `caisson.exportNote.<name>`,
      # a sentence the caisson top records in the export record for
      # them. A configuration learns its name and
      # its parent from where it is declared, so the option finalizes
      # each entry when it is read, with its attribute name, such as
      # `laptop` in `caisson.children.nixos.laptop`, and the
      # manifest of the childless evaluation of its parent. The core module of caisson
      # declares these options for every integration of the composed
      # library (`configurationsModuleOfLib`), whichever project added
      # it to `lib.caisson`, so a configuration evaluated over that
      # library imports this module beside it only to declare the
      # options twice.
      configurationsModuleOf = name: configurationsModuleFor [ name ];

      # The module that declares the options `configurationsModuleOf`
      # declares, for several integrations at once.
      configurationsModuleFor = names: {
        key = "caisson-configurations:${builtins.concatStringsSep "," names}";
        imports = [
          (
            { lib, ... }:
            let
              exported = lib.types.functionTo (lib.types.lazyAttrsOf lib.types.raw);
              byName = genAttrs names (name: configurationsOptionsOf { inherit lib exported; } name);
              setting = setting: builtins.mapAttrs (_: options: options.${setting}) byName;
            in
            {
              options.caisson = {
                children = setting "children";
                exported = setting "exported";
                exportNote = setting "exportNote";
              };
            }
          )
        ];
      };

      # The options `caisson.children.<name>`,
      # `caisson.exported.<name>`, and `caisson.exportNote.<name>` of the
      # integration `name`, in a configuration evaluated over the given
      # `lib`, by setting. Each entry of
      # `children` has the configuration type of the integration
      # (`configurationTypeOf`), built on that `lib`.
      # A library that composes the integration publishes the same type
      # as `lib.caisson.<name>.types.configuration`. The module system
      # builds the type of an option when the value of the option is
      # read, and caisson reads the configurations of an
      # integration only where a module defines them
      # (`integrationsDeclaringIn`). `exported` is the type of
      # `exported`, the same for every integration.
      configurationsOptionsOf =
        { lib, exported }:
        name:
        let
          manifest = lib.caisson-core.evalManifest;
          what = childName: "`caisson.children.${name}.${childName}`";
          finalize =
            childName: child:
            let
              # A deferred configuration is held as an entry, finalized
              # when its args are supplied.
              finalized =
                (
                  if lib.caisson-core.isDeferredConfiguration child then
                    lib.caisson-core.deferChild
                  else
                    lib.caisson-core.finalizeChild
                )
                  {
                    name = childName;
                    what = what childName;
                    parent = manifest.childlessManifest;
                  }
                  child;
            in
            if manifest == null then
              throw ''
                ${what childName} is declared in a module evaluation that carries no manifest
                (`lib.caisson-core.evalManifest` is null there). A child configuration is
                finalized with the manifest of its parent, so the module evaluation that
                declares `${childName}` cannot finalize it.
              ''
            else if manifest.childless then
              throw ''
                ${what childName} was read in the childless evaluation of the ${manifest.type}
                configuration. Its child configurations get the result of that evaluation. The childless evaluation
                leaves out the child configurations of the ${manifest.type}
                configuration, so `${childName}` has no value there. A child configuration
                got `${childName}` through its parent, or it got a value of the
                ${manifest.type} configuration whose definition reads `${childName}`.
                Guard such a definition with `!lib.caisson-core.evalManifest.childless`.
                The child configurations then get the value without that definition.
              ''
            else
              finalized;
        in
        {
          exported = lib.mkOption {
            type = exported;
            default = configurations: configurations;
            defaultText = lib.literalMD "every configuration declared";
            description = ''
              Function that selects which of the child ${name} configurations
              of this configuration it exports to its parent. Receives
              `caisson.children.${name}` and returns the subset to
              export; `_: { }` exports none. Each value it returns is one
              of the configurations it receives, under the name that
              configuration is exported under, and any other value is
              refused. The configurations each selected
              configuration exports are exported with it. The registry
              entries of a child configuration are not exported: the
              registry selectors of the caisson top choose those.
            '';
          };
          exportNote = lib.mkOption {
            type = lib.types.nullOr lib.types.str;
            default = null;
            example = "office NixOS configurations take the site prefix; lab NixOS configurations are not deployed from this flake";
            description = ''
              A sentence saying what `caisson.exported.${name}` does to the
              ${name} configurations it exports, for a selector that does
              more than export every configuration unchanged. The caisson top
              records it in the export record (`exportRecord` of the
              manifest it publishes) for each name published from those
              configurations, with the notes of the configurations nested in this configuration.
            '';
          };
          children = lib.mkOption {
            type = lib.types.lazyAttrsOf (configurationTypeOf lib name);
            default = { };
            apply = builtins.mapAttrs finalize;
            description = ''
              The child ${name} configurations of this
              configuration, by name: each is what
              `lib.caisson.${name}.mkConfiguration` returns, and reads
              back as its manifest. The manifest is finalized with the attribute
              name of the entry, such as `laptop` in `caisson.children.${name}.laptop`,
              and with this configuration as its parent. A child configuration
              sees this configuration without its child configurations, so a
              definition that reads one of them is guarded
              with `!lib.caisson-core.evalManifest.childless`.
            '';
          };
        };

      # The integrations of a composed library that own their
      # configurations: the names under `lib.caisson` whose value has the
      # `configurationsModule` that `mkIntegration` publishes. An alt
      # integration has none, since its configurations are declared
      # under the integration it evaluates the class of. The registries
      # are left out, since reading `lib.caisson.configs` checks the
      # registry against the integrations of the library. A project adds
      # an integration with a library overlay that sets
      # `lib.caisson.<name>` to the `namespace` of `mkIntegration`.
      integrationsOfLib =
        lib:
        let
          registries = [
            "modules"
            "configs"
            "libOverlays"
            "pkgOverlays"
            "evalDataDirs"
            "sourceDirs"
          ];
        in
        builtins.filter (
          name:
          !(builtins.elem name registries)
          && (
            let
              value = lib.caisson.${name};
            in
            builtins.isAttrs value && value ? configurationsModule
          )
        ) (builtins.attrNames lib.caisson);

      # The module that declares `caisson.children`, `caisson.exported`,
      # and `caisson.exportNote` for every integration of this library, which the core module of caisson
      # imports in every configuration evaluated over the library. It is
      # a value of the library, so the integrations are found once for
      # each composed library and not once for each evaluation, and it
      # is one module for all of them, as one module costs the module
      # system less than a module for each.
      configurationsModuleOfLib = configurationsModuleFor (integrationsOfLib final);

      # The classes of the configurations of the integrations of this
      # library, each once: the `class` of each integration that
      # `integrationsOfLib` finds. These are the keys an option keyed by
      # the class of a configuration takes
      # (modules/generic/caisson/classKeys.nix).
      configurationClasses = final.lists.unique (
        builtins.concatMap (
          name:
          let
            class = final.caisson.${name}.class or null;
          in
          if builtins.isString class then [ class ] else [ ]
        ) (integrationsOfLib final)
      );

      # The integrations whose configurations a configuration can
      # declare as child configurations: those whose `configurationsModule` its modules
      # import, read from its options: the names under
      # `caisson.children`.
      integrationsIn = options: builtins.attrNames (options.caisson.children or { });

      # Of `integrationsIn options`, the integrations whose
      # `caisson.children.<integration>` a module of the configuration
      # defines: those whose highest priority is above the priority of
      # an option default. The others hold no configurations, so neither
      # their configurations nor their `exported` selector is read, which
      # spares merging those options in every configuration for every
      # integration the configuration could hold.
      integrationsDeclaringIn =
        options:
        builtins.filter (name: options.caisson.children.${name}.highestPrio < 1500) (
          integrationsIn options
        );

      # The child configurations of an evaluated configuration,
      # by integration and then name, as the `children` an
      # integration's `evaluate` returns: the values of its
      # `caisson.children.<integration>` options, which finalize
      # each entry when read. An integration with none declared is left
      # out.
      childrenOf =
        { options, config }:
        filterAttrs (_: declared: declared != { }) (
          genAttrs (integrationsDeclaringIn options) (name: config.caisson.children.${name})
        );

      # True when `manifest` is the manifest of a caisson top, or of an
      # evaluation result of a caisson top evaluated per system: a
      # configuration with no configuration above it.
      isCaissonTop =
        manifest:
        let
          parent = manifest.parent or null;
          above = if (parent.type or null) == "system" then parent.parent or null else parent;
        in
        above == null || (above.type or "lib") == "lib";

      # The module that turns off the check of definitions of options
      # that do not exist (`_module.check`) in the evaluation it is
      # added to.
      uncheckedModule = {
        _file = "caisson:deferOptionCheck";
        _module.check = final.mkOverride 0 false;
      };

      # A package set that holds `path` alone, a path that no file is
      # under. home-manager and hjem import modules from the path of the
      # package set a configuration runs on (nixpkgs'
      # `nixos/modules/misc/assertions.nix`), so their module lists need
      # that set before any option can be read. The evaluation that
      # caisson reads the nested configurations, the exports and the
      # checks of such a configuration from builds those lists over this
      # set instead (`deferOptionCheckBeside`), so a package set selection
      # that fails fails that configuration alone.
      pkgSetPlaceholder = {
        path = "/caisson-pkg-set-placeholder";
      };

      # `pkgSetPlaceholder` with `lib`, the library of the composition,
      # for an evaluator that builds the evaluation of its modules from
      # the library of the package set it is given (terranix and
      # nixidy). The evaluation with the check off gets this set, and
      # `pkgsArgumentModule` gives its modules the package set of the
      # configuration.
      pkgSetPlaceholderWithLib = lib: pkgSetPlaceholder // { inherit lib; };

      # The module that gives the modules of an evaluation `pkgs` as the
      # module argument `pkgs`, over the set an evaluator gives them,
      # `pkgSetPlaceholderWithLib` in the evaluation with the check off.
      pkgsArgumentModule = pkgs: {
        _file = "caisson:pkgSetPlaceholder";
        _module.args.pkgs = final.mkForce pkgs;
      };

      # True when `module`, a module of a module list built over
      # `pkgSetPlaceholder`, is a file under the path of that set.
      isUnderPkgSetPlaceholder =
        module:
        (builtins.isString module || builtins.isPath module)
        && final.hasPrefix "${pkgSetPlaceholder.path}/" (toString module);

      # The module that stands for a file under the path of
      # `pkgSetPlaceholder`: a module with no options and no definitions.
      # The evaluation it is in has the check of definitions off, so the
      # definitions of the options that the file declares are dropped.
      pkgSetPlaceholderModule = file: {
        _file = toString file;
        key = "caisson:pkgSetPlaceholder:${toString file}";
      };

      # A module list for the evaluation with the check off: `placeholder`,
      # the list built over `pkgSetPlaceholder`, with each file under the
      # path of that set as `pkgSetPlaceholderModule`, and every other
      # module taken from `real`, the list built over the package set of
      # the configuration, at the same position.
      modulesOverPkgSetPlaceholder =
        { real, placeholder }:
        builtins.genList (
          index:
          let
            module = builtins.elemAt placeholder index;
          in
          if isUnderPkgSetPlaceholder module then
            pkgSetPlaceholderModule module
          else
            builtins.elemAt real index
        ) (builtins.length placeholder);

      # The module in the file `file`, with its imports read from the
      # module given the module argument `pkgs` as `pkgSetPlaceholder`
      # (`modulesOverPkgSetPlaceholder`). Everything else of the module
      # reads the arguments it is given. hjem's user module imports a
      # module from the path of `pkgs`.
      moduleOverPkgSetPlaceholder =
        file:
        let
          module = import file;
        in
        {
          _file = toString file;
          key = toString file;
          imports = [
            (setFunctionArgs (
              args:
              let
                imports = (module (args // { pkgs = pkgSetPlaceholder; })).imports or [ ];
              in
              module args
              // {
                imports = builtins.map (
                  imported: if isUnderPkgSetPlaceholder imported then pkgSetPlaceholderModule imported else imported
                ) imports;
              }
            ) (functionArgs module))
          ];
        };

      # `deferOptionCheck` for an evaluator whose module list needs the
      # package set of the configuration (`pkgSetPlaceholder`).
      # `unchecked` is the evaluation of the modules of `evaluation`
      # with their lists built over `pkgSetPlaceholder`
      # (`modulesOverPkgSetPlaceholder`, `moduleOverPkgSetPlaceholder`)
      # and `uncheckedModule` added. caisson reads `config`, `options`
      # and `graph` from it, so it finds the nested configurations,
      # the exports and the names of the checks without the package
      # set. `value` is `evaluation`, each attribute read after its
      # check passes, so a package set selection that fails fails each
      # value read from it. A caisson top gets `deferOptionCheck`, which
      # does not evaluate `unchecked`.
      deferOptionCheckBeside =
        manifest: unchecked: evaluation:
        let
          afterCheck = builtins.seq evaluation._module;
          kept = [
            "_type"
            "class"
            "extendModules"
            "type"
          ];
        in
        if isCaissonTop manifest then
          deferOptionCheck manifest evaluation
        else
          {
            value = builtins.mapAttrs (
              name: original: if builtins.elem name kept || name == "graph" then original else afterCheck original
            ) evaluation;
            inherit (unchecked) config options graph;
            confirm = value: afterCheck (assertionsConfirm evaluation value);
          };

      # A module that refuses the configuration it is added to with
      # `message`, where the check of definitions of options that do
      # not exist runs (`deferOptionCheck`). It defines that check
      # (`_module.check`) as an error, at a priority above the default
      # and below `uncheckedModule`. The evaluation the configuration
      # publishes runs the check, so each value read from it fails with
      # `message`. The evaluation with the check off, which caisson
      # reads the child configurations, the exports and the checks
      # from, takes `false` from `uncheckedModule` and never reads the
      # error. An argument of a constructor that caisson refuses but
      # does not need to find the outputs of a flake is refused this
      # way, so the refusal fails the outputs of that configuration
      # alone. Every refusal module has the same key, so a
      # configuration refused twice reports one of the refusals.
      refusalModule = message: refusalModuleRaising (throw message);

      # `refusalModule` for an error that is raised when `error` is
      # evaluated, such as an entry of a registry that throws when it is
      # read.
      refusalModuleRaising = error: {
        key = "caisson.refusal";
        _file = "caisson:refusal";
        _module.check = final.mkOverride 50 error;
      };

      # True when `module` is a module `refusalModule` made.
      isRefusalModule = module: builtins.isAttrs module && (module.key or null) == "caisson.refusal";

      # The error of a module `refusalModule` made, raised.
      raiseRefusal = module: module._module.check.content;

      # `deferOptionCheck` for an integration whose upstream entry point
      # returns a result built from its module evaluation, but not the
      # evaluation, so the evaluation cannot be extended. `evaluate` is
      # a function from a list of modules to what the entry point
      # returns for the modules of the configuration with those
      # added. The result holds `checked`, what the entry point returns
      # with none added, which the integration publishes, and
      # `unchecked`, what it returns with `uncheckedModule` added,
      # which the integration reads the options of caisson from. Each
      # is evaluated when it is read. A caisson top gets `checked` as
      # both, as in `deferOptionCheck`. The entry point decides which
      # read of `checked` checks the definitions and the assertions,
      # so the integration returns `confirm` itself
      # (`mkModuleConfiguration`), from a read of `checked` that does.
      deferOptionCheckOf =
        manifest: evaluate:
        let
          checked = evaluate [ ];
        in
        {
          inherit checked;
          unchecked = if isCaissonTop manifest then checked else evaluate [ uncheckedModule ];
        };

      # A module evaluation that checks for definitions of options that
      # do not exist when its value or one of its checks is read, and
      # not when caisson reads the configurations it declares, its
      # exports or the names of its checks.
      # `evaluation` is what `evalModules` returns, or a result built on
      # it that keeps its `extendModules`, such as the result of NixOS'
      # eval-config.
      #
      # The module system checks the definitions of an evaluation on
      # every read of its `config` or `options`. caisson reads those of
      # every configuration to find the outputs of a flake, so without
      # this one misspelled option in one configuration fails every
      # output. Here the modules are evaluated once more with the check
      # off (`_module.check`), and that evaluation is read throughout:
      #
      # - `value` is `evaluation` with each attribute read from the
      #   evaluation with the check off, after the check of `evaluation`
      #   passes. `extendModules`, `type`, `class` and `_type` are those
      #   of `evaluation`, so an extension of `value` is checked. An
      #   attribute the extension does not carry, which a wrapper of
      #   `evalModules` may add to its result alone, is that of
      #   `evaluation`.
      # - `config`, `options` and `graph` are those of the evaluation
      #   with the check off, which `mkModuleConfiguration` reads. The
      #   import graph holds no option values, so `value` holds it
      #   without the check too.
      # - `confirm` is a function that returns its argument after the
      #   check of `evaluation` passes and every assertion of the
      #   evaluation holds (`assertionsConfirm`). `mkModuleConfiguration`
      #   passes the derivation of each check of the configuration
      #   through it, so a check fails where the configuration fails,
      #   while its name is read from the evaluation with the check
      #   off.
      #
      # The check of `evaluation` merges its option tree and reads no
      # option value. Nothing else of `evaluation` is evaluated.
      #
      # This keeps a misspelled option or a failed assertion confined
      # to its configuration. An error in the structure of the
      # configuration tree fails every output of the caisson top. The
      # output names of a caisson top include the outputs of the
      # configurations nested in it, and Nix needs every name of an
      # attribute set before it returns any of them. A missing import or
      # a missing file is such an error. A refused
      # `caisson.forChildren.systems` (`checkedChildSystems` in caisson-core)
      # is one, and so is a missing ecosystem source
      # (`resolveEcosystemSrc`). A constructor called with an argument
      # its pattern does not name is one: Nix refuses the call, so there
      # is no configuration to read the integration, the systems or the
      # children from, as in `mkConfiguration { system = "x86_64-linux"; }`.
      # A `caisson.exported.<integration>` selector that fails is one,
      # since what it returns names the exported configurations, as in
      # `caisson.exported.nixos = _: throw "no";`.
      #
      # A refused argument that caisson does not need to find the
      # outputs is confined as a misspelled option is: the
      # configuration is evaluated without it, and a `refusalModule`
      # fails the check of the evaluation with the refusal. These are
      # refused this way: special arguments that name one caisson
      # supplies (`ecosystemSpecialArgsOf`), a selection that is not a
      # function, returns no list, or holds a module of another class
      # (`appliedSelection`), an inline module in a default selection
      # (`defaultSelectionOf`), a configuration with no module
      # (`configModuleOf`), the `overlays` of a system-manager
      # configuration, and a colmena node whose package set is not one.
      #
      # A package set that fails is not needed to find the outputs
      # either: the options of a configuration take the package set as
      # a module argument, which caisson reads no option through. An
      # evaluator whose module list imports modules from the path of the
      # package set builds that list over a placeholder in the
      # evaluation with the check off (`deferOptionCheckBeside`). An
      # evaluator that evaluates the modules on the library of the
      # package set gets the library of the composition in a placeholder
      # set there (`pkgSetPlaceholderWithLib`).
      #
      # An ecosystem source that is not of its ecosystem, and an
      # `ecosystemSrc` that is not a function (`ecosystemSrcRefusalOf`),
      # fail the configuration that reads them and nothing beside it
      # (`mkModuleConfiguration`). So does the `ecosystemSrc` of a
      # home-manager configuration that names a home-manager other than
      # the declared one, which the account of its source carries as its
      # refusal. A caisson top with no name, with configurations
      # registered for its integration, is refused (`configModuleOf`),
      # and so fails every output, as every refusal of a caisson top does. A configuration
      # of one integration declared under another (`configurationTypeOf`)
      # is a structure error, and so is a colmena hive whose nodes cannot
      # be read, and a NixOps4 member that is both a resource and a
      # composite.
      #
      # `manifest` is the manifest of the configuration. A caisson top
      # has nothing beside it to keep from failing, since every output is
      # read from it, so the evaluation of a caisson top is returned as
      # it is and evaluated once.
      deferOptionCheck = manifest: deferOptionCheckFollowing manifest (_: [ ]);

      # `deferOptionCheck` for an evaluation that holds separate module
      # evaluations whose check of definitions of options
      # that do not exist follows the check of the evaluation
      # (`_module.check`), as `perSystem` of a flake-parts or a
      # structural configuration does. `following` is a function from
      # the `config` of an evaluation to the results of those module
      # evaluations, each a `config`. With the check off, they are
      # read without their check, so the names of the checks they
      # declare and the outputs they define are read where one of them
      # defines an option that does not exist. Each attribute of
      # `value` and each check of the configuration (`confirm`) is read
      # after the check of each of them in `evaluation` passes. A
      # caisson top is evaluated with the check on, as in
      # `deferOptionCheck`, and reads them with their check.
      deferOptionCheckFollowing =
        manifest: following: evaluation:
        let
          isTop = isCaissonTop manifest;
          unchecked = evaluation.extendModules {
            modules = [ uncheckedModule ];
          };
          afterCheck =
            value:
            builtins.seq evaluation._module (
              builtins.foldl' (returned: nested: builtins.seq nested returned) value (following evaluation.config)
            );
          kept = [
            "_type"
            "class"
            "extendModules"
            "type"
          ];
        in
        if isTop then
          {
            value = evaluation;
            inherit (evaluation) config options graph;
            confirm = value: builtins.seq evaluation._module (assertionsConfirm evaluation value);
          }
        else
          {
            value = builtins.mapAttrs (
              name: original:
              if builtins.elem name kept then
                original
              else if name == "graph" then
                unchecked.graph
              else
                afterCheck (unchecked.${name} or original)
            ) evaluation;
            inherit (unchecked) config options graph;
            confirm = value: afterCheck (assertionsConfirm unchecked value);
          };

      # A function that returns `value` when every assertion of the
      # module evaluation `evaluation` holds, and fails with the
      # messages of those that do not hold. The assertions are the
      # entries of the option `assertions`, each
      # `{ assertion; message; }`, as NixOS, home-manager, nix-darwin
      # and system-manager declare it. An evaluation that declares no
      # option `assertions` has none.
      assertionsConfirm =
        evaluation: value:
        let
          failed = builtins.filter (entry: !entry.assertion) evaluation.config.assertions;
        in
        if !(evaluation.options ? assertions) || failed == [ ] then
          value
        else
          throw ''

            Failed assertions:
            ${builtins.concatStringsSep "\n" (builtins.map (entry: "- ${entry.message}") failed)}'';

      # True when `entry`, an entry of `caisson.exports.configurations`
      # of a configuration, belongs to that configuration as a reader of
      # the configurations of the integration `type`: no configuration
      # of `type` sits between the two, so the nearest configuration
      # above the entry that a reader of `type` stops at is that
      # configuration. The path of the entry runs from the children of that
      # configuration down to the entry, so the entry belongs to it
      # when no segment of the path before the last is of `type`.
      # Segments of other integrations and systems do not count. A
      # colmena configuration builds its nodes from the NixOS
      # configurations that belong to it in this sense:
      # `belongsHere "nixos"` keeps a NixOS configuration nested in a disk layout or a
      # structural group and leaves out a NixOS configuration nested
      # in a node.
      belongsHere = type: entry: !(builtins.any (segment: segment.type == type) (init entry.path));

      # The nearest configuration above `manifest` whose integration is
      # one of `types`, null when there is none. The manifest records
      # the nearest ancestor of each integration; of those, the nearest
      # is the ancestor with the most ancestors itself. A home-manager
      # configuration finds its parent NixOS or nix-darwin configuration
      # this way.
      nearestOf =
        types: manifest:
        builtins.foldl' (
          found: type:
          let
            candidate = (manifest.nearest or { }).${type} or null;
          in
          if candidate == null then
            found
          else if found == null || builtins.length candidate.ancestors > builtins.length found.ancestors then
            candidate
          else
            found
        ) null types;

      # The nearest configuration above `manifest` that has an
      # activation (`mkModuleConfiguration`'s `activation`), as its
      # childless manifest, or null when there is none. A home-manager
      # configuration nested in a NixOS configuration finds the NixOS
      # configuration. An nvf configuration nested in that home-manager
      # configuration finds the home-manager configuration.
      activatingAncestorOf =
        manifest:
        let
          found = builtins.filter (ancestor: (ancestor.activation or null) != null) (
            manifest.ancestors or [ ]
          );
        in
        if found == [ ] then null else last found;

      # The `activation` of a NixOS, nix-darwin or system-manager
      # configuration. Its identity is its system, `toplevel`, null for
      # a configuration that builds none, as the nixos-minimal
      # integration can produce. Its marker is a file under `/etc`,
      # which the module `activation-marker` of its class writes.
      #
      # Such a configuration is activated on the computer it describes.
      # A NixOS configuration nested in another NixOS configuration, such as an image,
      # is applied on a different computer than the configuration above,
      # and the marker under `/etc` that it finds there is the marker it
      # wrote, so it checks nothing above it: `standsAlone`.
      systemConfigurationActivation = {
        standsAlone = true;
        identity =
          manifest: if (manifest.outputs or { }) ? toplevel then manifest.outputs.toplevel.outPath else null;
        marker = _manifest: "/etc/caisson/marker.json";
      };

      # The file name of the marker of a configuration activated for a
      # user: the integration and the attribute name of the configuration
      # (`alice` for `caisson.children.home-manager.alice`), with the characters the shell would read inside double
      # quotes, and the path separator, replaced.
      markerFileName =
        manifest:
        "${manifest.type}-${
          builtins.replaceStrings [ "/" "\"" "$" "`" "\\" ] [ "_" "_" "_" "_" "_" ] (
            manifest.name or "default"
          )
        }.json";

      # The digest a marker holds for an identity: the SHA-256 of its
      # store path. Computing the store path runs the childless
      # evaluation and builds nothing, and the digest refers to no store
      # path, so a marker that holds it depends on nothing. The digest
      # is compared and not read as a path.
      digestOf = identity: builtins.hashString "sha256" identity;

      # What the activation of the configuration of `manifest` writes
      # into its marker: the digest of the identity in the result of its
      # childless evaluation (`digestOf`). `path` is the shell text of the path of
      # the marker. Null when the configuration has no activation or no
      # identity.
      markerOf =
        manifest:
        let
          activation = manifest.activation or null;
          childless = manifest.childlessManifest or manifest;
          identity = if activation == null then null else activation.identity childless;
        in
        if identity == null then
          null
        else
          {
            path = activation.marker childless;
            identity = digestOf identity;
            text = builtins.toJSON { identity = digestOf identity; };
          };

      # The profiles of the configuration of `manifest` that a switch of
      # the NixOS or nix-darwin configuration above sets,
      # `setBy = "systemConfiguration"` in its profile adapter (`profileAdapter` of
      # `activation`), by profile name. Each is the digest of the store
      # path the profile holds once the configuration is applied
      # (`digestOf`). The marker of the configuration above records
      # these digests for each configuration whose profiles it sets, and
      # the drift check of the configuration compares them
      # (`driftCheckOf`). Empty for a configuration without a profile
      # adapter, or whose profiles the configuration above does not set.
      profilesSetBySystemConfiguration =
        manifest:
        let
          adapter = (manifest.activation or { }).profileAdapter or null;
          profiles = if adapter == null then { } else (adapter manifest).profiles;
        in
        builtins.mapAttrs (_: profile: digestOf (toString profile.holds)) (
          final.filterAttrs (_: profile: profile.setBy == "systemConfiguration") profiles
        );

      # True when `entry`, an entry of `caisson.exports.configurations`
      # of the configuration of `manifest`, is activated by that
      # configuration: the entry has an activation, and the
      # configuration is the nearest one above it that has an
      # activation.
      activatedByOf =
        manifest: entry:
        let
          ancestor = activatingAncestorOf entry.manifest;
        in
        (entry.manifest.activation or null) != null
        && !(entry.manifest.activation.standsAlone or false)
        && ancestor != null
        && placeOf ancestor == placeOf manifest;

      # The configurations above the configuration of `manifest` that
      # its standalone activation checks for drift, nearest first.
      #
      # An activation that starts at a configuration also activates the
      # configurations nested in it, and those check nothing: they are
      # part of the same activation. The configurations above it are not
      # activated, and each of them can hold another version than the
      # source this configuration was built from. A configuration reads
      # more than its parent: `caisson.forChildren` of any configuration
      # above it adds to it, so a configuration two levels up can change
      # it without changing its parent. The check therefore covers each
      # configuration with an activation above it, and not only the
      # nearest. It stops at the first that stands alone, such as a NixOS
      # configuration, which is applied on the computer it describes;
      # what is above that one is applied on another computer.
      #
      # Empty for a configuration that has no activation, stands alone,
      # or cannot be activated apart from the configurations above it
      # (`activatedApartOf`): then only an activation that starts above
      # it activates it, and there is nothing to check.
      checkedAncestorsOf =
        manifest:
        let
          activating = builtins.filter (ancestor: (ancestor.activation or null) != null) (
            final.lists.reverseList (manifest.ancestors or [ ])
          );
          upToStandingAlone =
            ancestors:
            if ancestors == [ ] then
              [ ]
            else
              let
                nearest = builtins.head ancestors;
              in
              [ nearest ]
              ++ (
                if nearest.activation.standsAlone or false then [ ] else upToStandingAlone (builtins.tail ancestors)
              );
        in
        if
          (manifest.activation or null) == null
          || (manifest.activation.standsAlone or false)
          || !(activatedApartOf manifest)
        then
          [ ]
        else
          upToStandingAlone activating;

      # True when the configuration of `manifest` can be activated apart
      # from the configurations above it: the caisson top publishes it,
      # and with it its standalone activation, which every integration
      # with an activation publishes beside what it publishes of the
      # configuration (`homeConfigurations.<name>.activationPackage`,
      # `hjemConfigurations.<name>.caisson.activationPackage`, and
      # `activationPackage` of an nvf, nixvim, or nemacs configuration).
      #
      # The configuration is published under a name (`exportsOf`), and
      # the caisson top publishes the configurations exported to it. A
      # caisson top does so when it is not published under a name
      # itself, as a structural or flake-parts configuration. A caisson
      # top that is, such as a NixOS or a hjem configuration, publishes
      # its evaluated configuration and none of the configurations
      # nested in it.
      #
      # The `exported` selectors of the configurations above are not
      # read here, so a configuration that a selector leaves out on the
      # way up counts as published.
      activatedApartOf =
        manifest:
        let
          # The configurations above, from the caisson top down: the
          # ancestors without the manifest of the library and the nodes
          # of the systems.
          configurations = builtins.filter (
            ancestor:
            !(builtins.elem (ancestor.type or "lib") [
              "lib"
              "system"
            ])
          ) (manifest.ancestors or [ ]);
        in
        configurations != [ ]
        && exportsOf manifest != [ ]
        && exportsOf (builtins.head configurations) == [ ];

      # True when `entry`, an entry of `caisson.exports.configurations`
      # of the configuration of `manifest`, checks the marker of that
      # configuration when it is activated on its own: the configuration
      # is one of those the standalone activation of the entry checks
      # (`checkedAncestorsOf`).
      checksMarkerOf =
        manifest: entry:
        builtins.any (ancestor: placeOf ancestor == placeOf manifest) (checkedAncestorsOf entry.manifest);

      # Where a configuration is in the tree of configurations: the integration and the name
      # of each configuration from the caisson top down to it, the nodes of the
      # systems included. Configurations at the same depth have
      # different places, such as a home-manager configuration and a
      # hjem configuration nested in the same NixOS configuration, and the
      # manifests of the childless and the full evaluation of a
      # configuration have the same place.
      placeOf =
        manifest:
        builtins.map (node: "${node.type or "lib"}/${toString (node.name or "")}") (
          (manifest.ancestors or [ ]) ++ [ manifest ]
        );

      # The shell text with which the standalone activation of the
      # configuration of `manifest` checks for drift: for each
      # configuration above it that the activation does not activate
      # (`checkedAncestorsOf`), it compares the marker of that
      # configuration against the identity of that configuration as this
      # configuration was built for it, and prints a warning to standard
      # error when the marker is missing or names another identity. It
      # does not stop the activation. Empty when there is no such
      # configuration with an identity. `jq` is the path of a jq
      # executable, and `optionText` names the option that turns the
      # warning off, for the message.
      #
      # The activation that a configuration above runs as part of its
      # own activation holds no check: it activates this configuration
      # in the version it was built with.
      #
      # `profiles` are the profiles of this configuration that a switch
      # of the configuration above sets (`profilesSetBySystemConfiguration`),
      # the NixOS, nix-darwin, or system-manager configuration that
      # stands alone. The identity of the configuration above leaves out
      # its child configurations, so the identity is the same when this
      # configuration changes. For each such profile, the check also
      # compares the digest that the marker of the configuration above
      # records for this configuration with the digest of what the
      # profile holds in this configuration, and prints a warning when
      # they differ: then this configuration was built from another
      # version than the switch applied, and the profile holds what the
      # switch applied.
      driftCheckOf =
        {
          jq,
          optionText,
          profiles ? { },
        }:
        manifest:
        let
          self = "the ${manifest.type} configuration `${manifest.name or "(unnamed)"}`";
          # A line of the warning, quoted for the shell as it is. The
          # names in it are in backticks, which the shell would run
          # inside double quotes.
          say = text: "echo ${final.escapeShellArg text} >&2";
          # The name under which the marker of the configuration above records the
          # profiles of this configuration.
          key = markerFileName manifest;
          # The check against the marker of `ancestor`.
          checkAgainst =
            ancestor:
            let
              expected = ancestor.activation.identity ancestor;
              marker = ancestor.activation.marker ancestor;
              above = "the ${ancestor.type} configuration `${ancestor.name or "(unnamed)"}`";
              # The digest of the identity, quoted for the shell. A
              # digest is hexadecimal, so quoting it whole is enough.
              escaped = "'${digestOf expected}'";
              profileCheck = name: digest: ''
                _caissonProfile="$(${jq} -r --arg key ${final.escapeShellArg key} --arg name ${final.escapeShellArg name} '.profiles[$key][$name] // empty' < "$_caissonMarker")"
                if [ "$_caissonProfile" != '${digest}' ]; then
                  ${say "WARNING: the `${name}` profile of ${self}, which ${above} sets, holds another version than this configuration was built with."}
                  ${say "  digest of what ${above} put in the profile:"}
                  echo "    ''${_caissonProfile:-unknown}" >&2
                  ${say "  digest of what this configuration puts in the profile:"}
                  echo "    ${digest}" >&2
                  ${say "  Activate ${above} with this version of ${self},"}
                  ${say "  or set ${optionText} to false in ${self}."}
                fi
              '';
              # The checks of the profiles, each on separate lines after
              # the check of the identity, against the configuration
              # that stands alone, whose marker records them.
              profileChecks =
                if ancestor.activation.standsAlone or false then
                  final.concatStrings (final.mapAttrsToList (name: digest: "\n" + profileCheck name digest) profiles)
                else
                  "";
            in
            if expected == null then
              ""
            else
              ''
                _caissonMarker="${marker}"
                if [ ! -f "$_caissonMarker" ]; then
                  echo "WARNING: $_caissonMarker does not exist." >&2
                  ${say "  ${self} is nested in ${above},"}
                  ${say "  and the activation of ${above} has not recorded what it applied."}
                  ${say "  Activate ${above} as this configuration was built with it,"}
                  ${say "  or set ${optionText} to false in ${self}."}
                else
                  _caissonApplied="$(${jq} -r '.identity // empty' < "$_caissonMarker")"
                  if [ "$_caissonApplied" != ${escaped} ]; then
                    ${say "WARNING: ${self} was built for a version of ${above} that differs from the version that is applied."}
                    ${say "  digest of the version applied (its child configurations left out):"}
                    echo "    ''${_caissonApplied:-unknown}" >&2
                    ${say "  digest of the version built for (its child configurations left out):"}
                    echo "    "${escaped} >&2
                    ${say "  Activate ${above} as this configuration was built with it,"}
                    ${say "  or set ${optionText} to false in ${self}."}
                  fi${profileChecks}
                fi
              '';
        in
        final.concatStrings (builtins.map checkAgainst (checkedAncestorsOf manifest));

      # The standalone activation of a configuration: `package`, the
      # activation of the configuration without a check, with
      # `activate` replaced by a program that runs
      # `check` and then `activate` of `package` with the same
      # arguments. `check` is the text of the drift check
      # (`driftCheckOf`). The other entries of `package` are links to
      # those of `package`, so a tool that reads more than `activate`
      # finds them. `package` itself when `check` is empty, so a
      # configuration with nothing above it to check has one activation.
      # `activate` of the standalone activation is its `passthru`
      # attribute `activate`, whose `text` is the program.
      #
      # `omit` names entries of `package` the standalone activation
      # leaves out. `arguments` is shell text that the program runs
      # after `check` and before `activate` of `package`, which can
      # change the arguments with `set --`.
      standaloneActivationOf =
        {
          pkgs,
          package,
          check,
          omit ? [ ],
          arguments ? "",
        }:
        if check == "" then
          package
        else
          let
            activate = pkgs.writeTextFile {
              name = "activate";
              executable = true;
              text = ''
                #!${pkgs.runtimeShell}
                set -eu
                ${check}
                ${arguments}
                exec ${package}/activate "$@"
              '';
            };
          in
          pkgs.runCommand "${package.name}-standalone"
            {
              passthru = { inherit activate; };
            }
            ''
              mkdir $out
              for entry in ${package}/*; do
                ln -s "$entry" "$out/$(basename "$entry")"
              done
              rm -f $out/activate ${
                final.concatMapStringsSep " " (entry: "\"$out\"/${final.escapeShellArg entry}") omit
              }
              ln -s ${activate} $out/activate
            '';

      # The attribute name of a configuration, with the characters
      # the shell would read inside double quotes, and the path
      # separator, replaced, for use in a path.
      safeName =
        name:
        builtins.replaceStrings [ "/" "\"" "$" "`" "\\" ] [ "_" "_" "_" "_" "_" ] (
          if name == null then "default" else name
        );

      # A configuration that is a program a person runs, such as a
      # Neovim, kept in a separate Nix profile, the way a home-manager
      # configuration keeps its generations in the home-manager profile.
      #
      # `activationPackage` holds `activate`, which points the profile at
      # `package` with `nix build --profile`, which also makes the
      # profile a garbage-collector root. When the profile already
      # points at `package`, it changes nothing, so activating the same
      # generation again adds no generation to the profile. When the
      # profile has a `share/fonts` directory, `activate` refreshes the
      # fontconfig cache of it after a switch: every store directory has
      # the same modification time, so fontconfig keeps trusting the cache
      # of the directory that the profile held before, and lists no font
      # of the new one.
      #
      # Where the profile is depends on the configuration above. Nested
      # in a NixOS, nix-darwin, or system-manager configuration, it is a
      # profile of the system, `/nix/var/nix/profiles/caisson/<kind>/<name>`,
      # which that configuration activates as root. Nested in a home-manager configuration or a hjem
      # configuration, or as a caisson top, it is a profile of the user,
      # `$HOME/.local/state/caisson/profiles/<kind>/<name>`. The path
      # names `$HOME` and not `$XDG_STATE_HOME`: the units of a NixOS
      # configuration run without `$XDG_STATE_HOME`, and a shell may set it, and the
      # profile must be the same file for both. The
      # configuration above activates it each time it is activated
      # itself, so activating the configuration above puts the profile
      # back to what that configuration declares.
      #
      # `standaloneActivationPackage` is the activation of the profile on
      # its own (`standaloneActivationOf`): it checks for drift against
      # the configurations above (`driftCheckOf`, when `warn`), and
      # then runs `activate` of `activationPackage`. The configuration
      # above runs `activationPackage`, which checks nothing.
      #
      # `profile` is what the configuration above reads from the
      # manifest: the shell text of the path of the profile, whether it
      # is a profile of the system or of the user, and the `package` the
      # profile points at. The configuration above adds the `bin`
      # directory of the profile to the `PATH` of its shells, so every
      # program of the package is there.
      profileOf =
        {
          pkgs,
          manifest,
          kind,
          package,
          warn ? true,
        }:
        let
          ancestor = activatingAncestorOf manifest;
          ofSystem = ancestor != null && (ancestor.activation.standsAlone or false);
          name = safeName (manifest.name or null);
          path =
            if ofSystem then
              "/nix/var/nix/profiles/caisson/${kind}/${name}"
            else
              "$HOME/.local/state/caisson/profiles/${kind}/${name}";
          check =
            if warn then
              driftCheckOf {
                jq = "${pkgs.jq}/bin/jq";
                optionText = "`caisson.drift.warn`";
              } manifest
            else
              "";
          activationPackage = pkgs.writeTextFile {
            name = "${kind}-${name}-activation";
            destination = "/activate";
            executable = true;
            text = ''
              #!${pkgs.runtimeShell}
              set -eu
              profile="${path}"
              ${pkgs.coreutils}/bin/mkdir -p "$(${pkgs.coreutils}/bin/dirname "$profile")"
              if [ "$(${pkgs.coreutils}/bin/readlink -f "$profile" 2>/dev/null || true)" != '${package}' ]; then
                ${pkgs.nix}/bin/nix --extra-experimental-features nix-command build --no-link --profile "$profile" '${package}'
                if [ -d "$profile/share/fonts" ]; then
                  ${pkgs.fontconfig}/bin/fc-cache -f "$profile/share/fonts" || true
                fi
              fi
            '';
          };
        in
        {
          inherit activationPackage;
          standaloneActivationPackage = standaloneActivationOf {
            inherit pkgs check;
            package = activationPackage;
          };
          profile = {
            inherit
              path
              kind
              name
              package
              ;
            scope = if ofSystem then "system" else "user";
          };
        };

      # The entries of `caisson.exports.configurations` of the
      # configuration of `manifest` that it activates as profiles
      # (`profileOf`): those with a `profile`, evaluated for the system
      # of the configuration, whose nearest configuration above with an
      # activation is this configuration. A home-manager configuration
      # nested in this configuration activates the profiles nested in
      # that home-manager configuration, so those profiles are left out.
      profilesActivatedBy =
        manifest: configurations:
        builtins.filter (
          entry:
          (entry.manifest.outputs or { }) ? profile
          && (entry.manifest.system or null) == (manifest.system or null)
          && activatedByOf manifest entry
        ) configurations;

      # The assertion with which a configuration refuses `profiles`, the
      # entries it activates (`profilesActivatedBy`), when more than one
      # of them has the same profile path. The path of a profile is made
      # of its kind and its name (`profileOf`), so two configurations of
      # the same kind and name nested at different places under the
      # configuration of `manifest` would share the profile and its unit.
      # `what` names that configuration in the message, which lists each
      # such path with the places of the configurations that share it,
      # from below that configuration and without the nodes of the
      # systems.
      profileClashAssertionOf =
        manifest: what: profiles:
        let
          depth = builtins.length (manifest.ancestors or [ ]) + 1;
          pathOf = entry: entry.manifest.outputs.profile.path;
          showPlace =
            entry:
            builtins.concatStringsSep " / " (
              builtins.map (node: "${node.type} ${toString node.name}") (
                builtins.filter (node: (node.type or null) != "system") (
                  final.lists.drop depth ((entry.manifest.ancestors or [ ]) ++ [ entry.manifest ])
                )
              )
            );
          placesAt =
            path: unique (builtins.map showPlace (builtins.filter (entry: pathOf entry == path) profiles));
          clashing = builtins.filter (path: builtins.length (placesAt path) > 1) (
            unique (builtins.map pathOf profiles)
          );
        in
        {
          assertion = clashing == [ ];
          message = ''
            caisson: ${what} activates more than one configuration with the same profile path.
            ${builtins.concatStringsSep "\n" (
              builtins.map (path: "  ${path}: ${builtins.concatStringsSep ", " (placesAt path)}") clashing
            )}
            Give each of these configurations a different name.
          '';
        };

      # The fontconfig directory entries for the profiles in `paths`, the
      # paths of the profiles as shell text that may name `$HOME`: an
      # entry for the `share/fonts` directory of each, with `~` written
      # for `$HOME`, which fontconfig expands. A profile with no such
      # directory adds no font, and fontconfig ignores the entry.
      profileFontDirsOf =
        paths:
        builtins.concatStringsSep "" (
          builtins.map (
            path: "<dir>${builtins.replaceStrings [ "$HOME" ] [ "~" ] path}/share/fonts</dir>\n"
          ) paths
        );

      # The same entries as a fontconfig file, for a configuration that
      # has no option for them.
      profileFontsConfOf = paths: ''
        <?xml version="1.0"?>
        <!DOCTYPE fontconfig SYSTEM "urn:fontconfig:fonts.dtd">
        <fontconfig>
        ${profileFontDirsOf paths}</fontconfig>
      '';

      isManifest = value: builtins.isAttrs value && (value._type or null) == "caisson-manifest";

      # How a configuration is published: the exports its manifest
      # records in `exportsTo`, as a list, empty for a configuration
      # that is not published under a name (structural, flake-parts).
      # An integration may give one export or a list of them; an export
      # with `only` applies to the configurations whose manifest it
      # holds true for. The entry of a deferred configuration
      # (`caisson-core.deferChild`) is published in the same way, from
      # the `exportsTo` its `record` holds: `value` and `only` receive
      # the entry, which holds its name, type, class and parent.
      exportsOf =
        manifest:
        let
          recorded = manifest.exportsTo or null;
          all =
            if recorded == null then
              [ ]
            else if builtins.isList recorded then
              recorded
            else
              [ recorded ];
        in
        builtins.filter (exportsTo: (exportsTo.only or (_: true)) manifest) all;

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

      # The checks the modules of a configuration declare in `caisson.checks`, by name,
      # from the option and its value: each entry with its
      # `derivation`, null for an annotation, `category`,
      # `description`, `enable`, `top`, the test caisson top whose
      # checks the entry declares, and `code`, the positions of the
      # definitions of the entry (`definitionCodeOf`).
      #
      # The checks are listed from the names of the entries, from the
      # `enable` of each entry, from whether its `top` is null, and, for
      # an entry with a `top`, from the names of the checks of its test
      # caisson top for the system (`checksOfConfiguration`). Listing
      # reads no other field. An entry that throws when its `top` or its
      # `enable` is read, such as an entry whose definitions the module
      # system refuses, which define a field that does not exist
      # (`enabel`) or a value of the wrong type (`enable = "no"`), is
      # listed under its name, with `unreadable` set. Its `derivation`
      # and its `category` fail with that error, its `enable` is true,
      # and its `top` and its `description` are null. The checks of the
      # other entries and of the other configurations are listed and
      # evaluate. Nix catches a throw and no other error of evaluation,
      # so an entry whose `top` or `enable` fails with another error,
      # such as an attribute that is missing, fails the listing of the
      # checks of every configuration. The other fields of every entry,
      # `derivation`, `category`, and `description`, are read where a
      # check of the configuration is built, and an error there fails
      # each check of the configuration (`declarationsConfirm`).
      checkDeclarationsOf =
        { option, value }:
        builtins.mapAttrs (
          name: entry:
          let
            code = definitionCodeOf option name;
            listed = builtins.seq (entry.top == null) (builtins.seq entry.enable null);
          in
          if (builtins.tryEval listed).success then
            {
              inherit (entry)
                derivation
                category
                description
                enable
                top
                ;
              inherit code;
            }
          else
            {
              derivation = listed;
              category = listed;
              description = null;
              enable = true;
              top = null;
              unreadable = true;
              inherit code;
            }
        ) value;

      # `value`, after every field of every declaration of
      # `declarations`, a set of declarations by name
      # (`checkDeclarationsOf`), is read: its `top`, `enable`,
      # `category`, `description`, and whether its `derivation` is null.
      # The error of a declaration that is `unreadable` is raised. A
      # declaration that names in `option` the option of another module
      # that defines its `derivation`, such as `checks.<name>` under
      # `perSystem` of a flake-parts configuration, has that derivation
      # read where the check of that declaration is built.
      declarationsConfirm =
        declarations: value:
        builtins.foldl' (
          returned: declaration:
          if declaration.unreadable or false then
            builtins.seq declaration.derivation returned
          else
            builtins.seq (declaration.top == null) (
              builtins.seq declaration.enable (
                builtins.seq (declaration.category == null) (
                  builtins.seq (declaration.description == null) (
                    if (declaration.option or null) == null then
                      builtins.seq (declaration.derivation == null) returned
                    else
                      returned
                  )
                )
              )
            )
        ) value (builtins.attrValues declarations);

      # The positions of the definitions that declare the child
      # configurations of a configuration, from its options: by
      # integration and then attribute name (`laptop` for
      # `caisson.children.nixos.laptop`), the positions
      # `definitionCodeOf` gives for that name in
      # `caisson.children.<integration>`. Reading the definitions
      # finalizes no configuration, so the childless evaluation records
      # them too, and the child configurations get them there.
      childrenCodeOf =
        options:
        genAttrs (integrationsDeclaringIn options) (
          integration:
          let
            option = options.caisson.children.${integration};
            names = unique (
              builtins.concatMap (
                definition: if builtins.isAttrs definition.value then builtins.attrNames definition.value else [ ]
              ) option.definitionsWithLocations
            );
          in
          genAttrs names (definitionCodeOf option)
        );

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
      # module the graph reaches under several paths is read at its
      # first occurrence.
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
          # module read from a file is the path of the file, a string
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
      # `registries` reads the entries that no evaluation result
      # gathered at the caisson top evaluated (`registriesCheckOf`).
      #
      # The evaluation of an entry holds the entry, the modules it
      # imports, and a module that receives every definition no option
      # declares, as the value of `_module.freeformType`. A definition
      # under `caisson` that the module receives is a definition that
      # no module the entry imports declares. The special arguments of
      # the evaluation are the library as `lib` and each name that a
      # module of the evaluation asks for (`specialArgsOf`), as a value
      # that throws when it is read. Without nixpkgs'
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
      # module declares nothing at the option. A definition is read
      # along the options the framework module declares, down to the
      # first option or to the first name the framework module
      # declares nothing under, so the value of an option is never
      # read. An entry is null where its evaluation throws, such as an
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
          # A module as the module system reads it: a path or a string
          # is the file it names, imported.
          loaded =
            module: if builtins.isPath module || builtins.isString module then import module else module;
          # The names a module asks for, as `builtins.functionArgs`
          # gives them, beyond those the module system gives.
          askedBy =
            module:
            if isCallable module then
              builtins.filter (name: !builtins.elem name moduleSystemArgs) (
                builtins.attrNames (functionArgs module)
              )
            else
              [ ];
          # The modules a module imports, read with every name it asks
          # for and `config` and `options` as values that throw, and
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
          # or a module it imports at any depth asks for, beyond those
          # the module system gives, as a value that throws when it is
          # read. The module system reads a name the special arguments
          # hold from them, and any other name from `config`, which
          # recurs while the module system collects the imports. An
          # evaluator passes some names as special arguments, such as
          # `modulesPath` or `osClass`, and a configuration may pass
          # more through `ecosystemArgs`, so the names are read from the
          # modules. A module whose imports throw, read this way,
          # contributes the names it asks for and no import, and its
          # evaluation throws too. A file is read once, so a cycle of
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
          # `mkDefinition`. No condition of `mkIf` is read.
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
          # The options a definition at `loc` defines, read along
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

      # The check `registries` of a caisson top for `system`, by name,
      # the default check every caisson top carries.
      #
      # It checks that every entry of the registries of the library can
      # be read. A directory reader (`mkModules`, `mkLibOverlays`,
      # `mkPkgOverlays`, `mkEvalDataDirs`, `mkSourceDirs`) lists every
      # entry of the directory it reads, and an entry that is not what
      # the directory holds throws when it is read, and so does an entry
      # of a group of `configs` that names no integration. Nothing else
      # reads every entry of `configs`, so without this check a stray
      # file there, or a group under the wrong name, would vanish from
      # the registry unreported. A module of a class that the library
      # registers itself whose file throws when it is imported cannot be
      # read either (`loadedModule`).
      #
      # It checks that every registry entry that defines an option under
      # `caisson` imports a module that declares that option. It reads
      # the entries that the evaluation results gathered at the caisson
      # top evaluated (`registryEntriesOf`, `checkNodesOf`), each
      # evaluation result that is for `system` or for no system, as
      # those results evaluated them. It reads each entry of the module
      # classes that the library registers itself which none of those
      # results evaluated as the entry evaluates alone
      # (`registryEntriesAlone`). It skips such an entry when its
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
            `core` of the class, which a flake that lists caisson in `projects` reads as
            `closure-lib.caisson.modules.<class>."caisson/core"`.
          '';
          # The entries of the registries of the library that throw when
          # they are read, as `<registry>.<class>.<name>` or
          # `<registry>.<name>`, a name quoted where Nix would quote it.
          registered = final.caisson-core.libManifest or { };
          showName =
            name: if builtins.match "[a-zA-Z_][a-zA-Z0-9_'-]*" name != null then name else builtins.toJSON name;
          unreadableIn =
            prefix: entries:
            builtins.map (name: "${prefix}.${showName name}") (
              builtins.filter (name: !(builtins.tryEval (builtins.seq entries.${name} true)).success) (
                builtins.attrNames entries
              )
            );
          unreadableByClass =
            prefix: registry:
            builtins.concatMap (class: unreadableIn "${prefix}.${showName class}" registry.${class}) (
              builtins.attrNames registry
            );
          # The number of modules `module` loads before any of them is
          # given its arguments: the module, and each module that a
          # loaded module that is an attribute set imports. A path or a
          # string is the file it names, imported. A file is read once,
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
              builtins.map (name: "modules.${showName class}.${showName name}") (
                builtins.filter (
                  name: !hasInfix "/" name && !(builtins.tryEval (loadedModule registry.${class}.${name})).success
                ) (builtins.attrNames registry.${class})
              )
            ) (builtins.attrNames registry);
          # The registry of configurations is read twice: as the manifest
          # holds it, where an entry a directory reader refused throws,
          # and as the library holds it, where an entry of a group that
          # names no integration throws.
          unreadable = unique (
            builtins.concatMap (registry: unreadableByClass registry (registered.${registry} or { })) [
              "modules"
              "configs"
              "evalDataDirs"
              "sourceDirs"
            ]
            ++ unreadableByClass "configs" (final.caisson.configs or { })
            ++ builtins.concatMap (registry: unreadableIn registry (registered.${registry} or { })) [
              "libOverlays"
              "pkgOverlays"
            ]
            ++ unimportable
          );
          unreadableMessage = ''
            caisson: these registry entries throw when they are read:

            ${builtins.concatStringsSep "\n" (builtins.map (name: "  ${name}") unreadable)}

            Each entry of a directory that `mkModules`, `mkLibOverlays` or `mkPkgOverlays`
            reads is a directory that holds a default.nix, or a symlink to such a directory.
            Each entry of a directory of a kind that `mkEvalDataDirs` or `mkSourceDirs`
            reads is a directory, or a symlink to a directory. Any other entry of the
            directory throws when it is read. Each group of `configs` names an integration,
            and an entry of a group that names none throws when it is read. A module whose
            file throws when it is imported throws when it is read. Reading one of these
            entries gives its error, which names the file or the group, or is the error of
            the file. Move each where its error says, fix its file, or register the entries
            by hand.
          '';
          # Finding the undeclared definitions reads the entries, so it
          # waits until every entry can be read.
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
              description = "every registry entry can be read, and every registry entry that defines an option under `caisson` imports a module that declares it";
              # The position of the attribute `registries` in this file.
              code = if position == null then [ ] else [ position ];
            };
          };
        in
        declared;

      # The checks a configuration records for a system, by name: the
      # default checks for that system and the checks its modules
      # declare for that system (`checkDeclarationsOf`). `what` names
      # the configuration in the messages, `type` its integration, and
      # `defaults` are the default checks by name, each
      # `{ derivation; category; description; code; }`, where `code`
      # holds the positions that declare the default check.
      #
      # A declaration with a `derivation` declares a check, and it
      # names its category. A declaration may name the option that
      # defines it in `option`, as the messages name it, such as
      # `checks.<name>` for an entry of flake-parts' `checks`. One that
      # names none is defined in `caisson.checks.<name>`. A declaration
      # without a `derivation` annotates the default check of the same name: its `category`
      # and `description` replace those of the default where they are
      # given, and its `enable` is the `enable` of the check. A
      # declaration with a `derivation` under the name of a default
      # check, a declaration without a `derivation` that has no default check to
      # annotate, and a check with no category are refused, each when
      # the `derivation`, the `category`, or the `refusal` of its entry
      # is read. The `refusal` of an entry is null for an entry that is
      # not refused. Listing the checks reads the names and the `enable`
      # of the declarations and no other field of them, so whether a
      # declaration is refused changes no name, and listing throws no
      # refusal. A declaration that is `unreadable`
      # (`checkDeclarationsOf`) is gathered under its name, and its
      # `derivation` and its `category` fail with the error of the
      # module system.
      #
      # A declaration with a `top` declares the checks of a test caisson
      # top for `system`, the system of the evaluation result
      # (`topChecksOf`). Each recorded check carries `top`, null for a
      # check that no such declaration declares. A check of a test
      # caisson top that has the name of another check of the
      # configuration is listed once under that name, and its
      # `derivation`, its `category`, and its `refusal` fail with the
      # message that refuses the clash.
      checksOfConfiguration =
        {
          what,
          type,
          system,
          defaults,
        }:
        allDeclarations:
        let
          fromTops = filterAttrs (_: declaration: (declaration.top or null) != null) allDeclarations;
          declarations = builtins.removeAttrs allDeclarations (builtins.attrNames fromTops);
          # The enabled checks of the configuration other than
          # `evaluation`, as the refusal of an annotation of the check
          # `evaluation` names them.
          enabledOthers =
            let
              listed = declared // fromTop;
              names = builtins.filter (name: name != "evaluation" && listed.${name}.enable) (
                builtins.attrNames listed
              );
              quoted = builtins.map (name: "`${name}`") names;
              count = builtins.length quoted;
            in
            if count == 0 then
              "another of its checks is enabled"
            else if count == 1 then
              "its check ${builtins.head quoted} is enabled"
            else if count == 2 then
              "its checks ${builtins.head quoted} and ${last quoted} are enabled"
            else
              "its checks ${builtins.concatStringsSep ", " (init quoted)}, and ${last quoted} are enabled";
          entryOf =
            name:
            let
              default = defaults.${name} or null;
              declaration = declarations.${name} or null;
              option = "`caisson.checks.${name}` of ${what}, defined at ${showCode declaration.code},";
              # `{ message; }`, the message that refuses the entry, or
              # null for an entry that is not refused. Whether an entry
              # with `enable = false` is refused is read where the
              # checks are listed, without its message.
              refusal =
                if default == null then
                  if declaration.derivation == null && name == "evaluation" then
                    {
                      message = ''
                        caisson: ${option} annotates the check `evaluation`, and the configuration
                        has no check of that name: it has the check `evaluation` only where none of
                        its other checks is enabled, and ${enabledOthers}. Remove the entry, or turn
                        off those checks.
                      '';
                    }
                  else if declaration.derivation == null then
                    {
                      message = ''
                        caisson: ${option} annotates the check `${name}`, and the configuration
                        has no check of that name: the ${type} integration declares no default
                        check `${name}`${
                          if type == "flake-parts" then ", and no module defines `checks.${name}` for the system" else ""
                        }. Give the entry a `derivation` and a `category` to declare a check.
                      '';
                    }
                  else if declaration.category == null then
                    {
                      message = ''
                        caisson: ${option} declares a check and names no `category`. Name a
                        category declared in `caisson.checkCategories`, such as `build` or `eval`.
                      '';
                    }
                  else
                    null
                else if declaration != null && declaration.derivation != null then
                  if (declaration.option or null) == null then
                    {
                      message = ''
                        caisson: ${option} sets a `derivation`, and the ${type} integration declares a
                        default check named `${name}`, which checks this:
                          ${default.description}
                        Declare the check under another name, or leave `derivation` out to
                        annotate the default check.
                      '';
                    }
                  else
                    {
                      message = ''
                        caisson: `${declaration.option}` of ${what}, defined at ${showCode declaration.code},
                        defines a check under the name of a default check: the ${type} integration
                        adds the check `${name}` itself, which checks this:
                          ${default.description}
                        Rename `${declaration.option}`. To give the default check a category or a
                        description, or to turn it off, define `caisson.checks.${name}` without a
                        `derivation` in place of `${declaration.option}`.
                      '';
                    }
                else
                  null;
              refused = value: if refusal == null then value else throw refusal.message;
              inherit (declaration) enable;
            in
            if default == null then
              builtins.removeAttrs declaration [
                "option"
                "unreadable"
              ]
              // {
                derivation = refused declaration.derivation;
                category = refused declaration.category;
                refusal = refused null;
                inherit enable;
                top = null;
              }
            else if declaration == null then
              {
                inherit (default)
                  derivation
                  category
                  description
                  code
                  ;
                enable = true;
                refusal = null;
                top = null;
              }
            else
              {
                derivation = refused default.derivation;
                category = refused (
                  if declaration.category != null then declaration.category else default.category
                );
                description =
                  if declaration.description != null then declaration.description else default.description;
                refusal = refused null;
                inherit enable;
                code = default.code ++ declaration.code;
                top = null;
              };
          declared = genAttrs (unique (
            builtins.attrNames defaults ++ builtins.attrNames declarations
          )) entryOf;
          fromTop = builtins.foldl' (
            gathered: name:
            let
              checks = topChecksOf {
                inherit
                  what
                  type
                  system
                  defaults
                  name
                  ;
                declaration = fromTops.${name};
              };
              # A check of the test caisson top under the name of
              # another check of the configuration is listed once under
              # that name, and refused where it is read. It is enabled
              # where either check is.
              clashed =
                checkName: check:
                let
                  other = declared.${checkName} or gathered.${checkName} or null;
                  message = ''
                    caisson: `caisson.checks.${name}` of ${what}, defined at ${showCode fromTops.${name}.code},
                    declares the check `${checkName}` of its test caisson top, and the
                    configuration declares another check of that name. Rename the entry or the check.
                  '';
                in
                if other == null then
                  check
                else
                  check
                  // {
                    derivation = throw message;
                    category = throw message;
                    refusal = throw message;
                    enable = other.enable || check.enable;
                    code = other.code ++ check.code;
                  };
            in
            gathered // builtins.mapAttrs clashed checks
          ) { } (builtins.attrNames fromTops);
        in
        declared // fromTop;

      # The checks that the declaration `name` with a `top` declares for
      # `system`, by name: for each check of `top.checks.<system>`, the
      # test caisson top, an entry named `<name>-<check>`. Its category
      # and description are those of the declaration where it gives
      # them, then those of the check record of the test caisson top
      # (`caisson.manifest.checkRecord`) where it is a caisson top, and
      # the category is `build` where neither gives a category. The
      # categories the test caisson top declares are recorded among the
      # categories of the configuration (`categoriesOfTops`). `top` holds
      # `name`, the name of the declaration, `check`, the name of the
      # check in the test caisson top, and `record`, the entry of its
      # check record, null for a test caisson top that publishes none. A
      # declaration with a `top` that also sets a `derivation`, that
      # has the name of a default check of the integration, or that
      # carries a `refusal`, the message of the integration that
      # recorded it, is refused. Each check of its test caisson top is
      # still listed under its name, and is refused when its
      # `derivation`, its `category`, or its `refusal` is read. A test
      # caisson top that has no `checks`, whose `checks` are not an
      # attribute set, or whose checks for `system` throw when they are
      # read or are not an attribute set, gives a single entry, named
      # `<name>`, whose `derivation`, `category`, and `refusal` fail
      # with that error, so the other checks of the configuration and
      # the checks of the other configurations are listed and evaluate.
      # Nix catches a throw and no other error of evaluation, so a test
      # caisson top whose `checks` fail with another error, such as an
      # attribute that is missing, fails the listing of the checks of
      # every configuration.
      topChecksOf =
        {
          what,
          type,
          system,
          defaults,
          name,
          declaration,
        }:
        let
          option = "`caisson.checks.${name}` of ${what}, defined at ${showCode declaration.code},";
          top = declaration.top;
          published = if builtins.isAttrs (top.checks or null) then top.checks.${system} or { } else null;
          manifest = (top.caisson or { }).manifest or null;
          records = if builtins.isAttrs manifest then (manifest.checkRecord or { }).${system} or { } else { };
          # `{ message; }`, the message that refuses the declaration,
          # or null for a declaration that is not refused.
          refusal =
            if (declaration.refusal or null) != null then
              { message = declaration.refusal; }
            else if declaration.derivation != null then
              {
                message = ''
                  caisson: ${option} sets both a `derivation` and a `top`. An entry with a
                  `top` declares the checks of that caisson top; declare a single check in a
                  separate entry.
                '';
              }
            else if defaults ? ${name} then
              {
                message = ''
                  caisson: ${option} sets a `top`, and the ${type} integration declares a
                  default check named `${name}`. Declare the test caisson top under another name.
                '';
              }
            else
              null;
          refused = value: if refusal == null then value else throw refusal.message;
          entryFor =
            check: derivation:
            let
              record = records.${check} or null;
              fromRecord = field: if record == null then null else record.${field} or null;
              category =
                if declaration.category != null then
                  declaration.category
                else if fromRecord "category" != null then
                  fromRecord "category"
                else
                  "build";
            in
            {
              name = "${name}-${check}";
              value = {
                derivation = refused derivation;
                category = refused category;
                description =
                  if declaration.description != null then declaration.description else fromRecord "description";
                refusal = refused null;
                inherit (declaration) enable code;
                top = {
                  inherit name check record;
                };
              };
            };
          # Null where the checks of the test caisson top for `system`
          # are an attribute set, and the error of reading them
          # otherwise.
          unlisted =
            if builtins.isAttrs published then
              null
            else if !(top ? checks) then
              throw ''
                caisson: ${option} declares the checks of a test caisson top, and
                the test caisson top has no `checks`.
              ''
            else if !(builtins.isAttrs top.checks) then
              throw ''
                caisson: ${option} declares the checks of a test caisson top, and
                `checks` of the test caisson top is not an attribute set of checks by system,
                but a ${builtins.typeOf top.checks}.
              ''
            else
              throw ''
                caisson: ${option} declares the checks of a test caisson top, and
                `checks.${system}` of the test caisson top is not an attribute set of checks,
                but a ${builtins.typeOf published}.
              '';
        in
        if (builtins.tryEval unlisted).success then
          builtins.listToAttrs (builtins.attrValues (builtins.mapAttrs entryFor published))
        else
          {
            ${name} = {
              derivation = unlisted;
              category = unlisted;
              refusal = unlisted;
              inherit (declaration) description enable code;
              top = null;
            };
          };

      # The categories of checks that `declarations` declare, a list of
      # attribute sets of categories by name, each
      # `{ description; volatile; code; }`, merged into a single
      # attribute set. A name that several declarations declare has the same `description` and
      # `volatile` in each declaration, and it carries the positions of
      # all of them; a name declared with different properties is
      # refused when its entry is read. A declaration with `unreadable`
      # set, whose `description` and `volatile` fail with the error of
      # the module system, gives way to any other declaration of the
      # name, so the error fails the checks of the configuration that
      # declares it and not the checks of a category another
      # configuration declares too.
      categoriesUnion = builtins.foldl' (
        merged: declared:
        merged
        // builtins.mapAttrs (
          name: category:
          let
            seen = merged.${name} or null;
            show =
              entry:
              "description ${builtins.toJSON entry.description}, volatile ${
                if entry.volatile then "true" else "false"
              }, at ${showCode entry.code}";
          in
          if seen == null || (seen.unreadable or false) then
            category
          else if category.unreadable or false then
            seen
          else if seen.description == category.description && seen.volatile == category.volatile then
            seen // { code = unique (seen.code ++ category.code); }
          else
            throw ''
              caisson: the check category `${name}` is declared with different properties:
                ${show seen}
                ${show category}
              A category has the same description and volatility wherever it is declared.
            ''
        ) declared
      ) { };

      # A path by the attribute names of configurations, as an
      # address under the `children` of the manifests from where it
      # starts.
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

      # The direct child configurations of the configuration of
      # `manifest` whose checks are gathered: its children, those
      # evaluated per system inside their systems included, each with
      # its attribute name and its path from `manifest`. The entry of
      # a deferred configuration is left out, since nothing in a
      # deferred configuration is evaluated before its args are given.
      # A package config is left out too, since its sets are not checks.
      checkChildrenOf =
        manifest:
        let
          children = manifest.children or { };
          segment = type: name: { inherit type name; };
          direct = builtins.concatMap (
            integration:
            builtins.map (name: {
              inherit name;
              manifest = children.${integration}.${name};
              namePath = [ (segment integration name) ];
            }) (builtins.attrNames children.${integration})
          ) (builtins.filter (integration: integration != "system") (builtins.attrNames children));
          bySystem = builtins.concatMap (
            system:
            let
              node = children.system.${system};
            in
            builtins.concatMap (
              integration:
              builtins.map (name: {
                inherit name;
                manifest = node.children.${integration}.${name};
                namePath = [
                  (segment "system" system)
                  (segment integration name)
                ];
              }) (builtins.attrNames node.children.${integration})
            ) (builtins.attrNames (node.children or { }))
          ) (builtins.attrNames (children.system or { }));
        in
        builtins.filter (child: isManifest child.manifest && child.manifest.type != "nixpkgs") (
          direct ++ bySystem
        );

      # The configurations whose checks a configuration gathers: the
      # configuration of `manifest` and the configurations nested in
      # that configuration, at any depth, whatever the `exported` selectors
      # export. Each comes with `namePath`, its path from `manifest` by
      # attribute names, a list of `{ type, name }` segments
      # whose `type` is the integration, with the system of an
      # evaluation result above its name.
      checkNodesOf =
        manifest:
        [
          {
            inherit manifest;
            namePath = [ ];
          }
        ]
        ++ builtins.concatMap (
          child:
          builtins.map (node: node // { namePath = child.namePath ++ node.namePath; }) (
            checkNodesOf child.manifest
          )
        ) (checkChildrenOf manifest);

      # The checks gathered at the configuration of `manifest`, by
      # system and then published name: the checks with `enable` that
      # that configuration and the configurations nested in it
      # record (`checkNodesOf`).
      # A check is named as a configuration is in an output keyed by
      # system (`namedByPath`): its path is the `namePath` of the
      # configuration that declares it without the systems, then
      # `{ type = "check"; name; }` for the check, and the names are
      # `caisson-core.elide` over the paths of the checks gathered for
      # every system, so a check has the same name under each system it
      # is gathered for. A check whose name
      # is alone keeps it: the check `toplevel` of the only NixOS
      # configuration is `toplevel`. Checks of the same name gain the
      # segments that tell them apart: the check `toplevel` of the
      # NixOS configurations `nas-1` and `nas-2` are `nas-1/toplevel`
      # and `nas-2/toplevel`, and those of a NixOS configuration and a
      # system-manager configuration both named `box` are
      # `nixos/box/toplevel` and `system-manager/box/toplevel`. The
      # segments kept are those from the first segment at which the
      # paths differ, and a path that ends there keeps its check name
      # alone: the check `toplevel` of the NixOS configuration `laptop`
      # and that of the NixOS configuration `installer` nested in it
      # are `toplevel` and `installer/toplevel`. Each
      # entry holds the check as the manifest records it, its name
      # there as `checkName`, its `namePath`, its `path`, `staged`,
      # whether that configuration is nested in the configuration of
      # `manifest` and declares stages, and `volatile`, from its
      # category.
      #
      # The categories are those the configurations declare, together
      # (`categoriesUnion`). An entry is refused when it is read in
      # three cases: no configuration declares its category, its
      # category is declared with different properties, or `staged`
      # holds. The names of the checks are read without the entries,
      # so the derivation of a refused check fails and the other checks
      # evaluate. Checks that still share a published name for a system
      # are refused where the names are read.
      gatheredChecksOf =
        manifest:
        let
          nodes = checkNodesOf manifest;
          categories = categoriesUnion (builtins.map (node: node.manifest.checkCategories or { }) nodes);
          systems = unique (
            builtins.concatMap (node: builtins.attrNames (node.manifest.checks or { })) nodes
          );
          entries = builtins.concatMap (
            node:
            let
              recorded = node.manifest.checks or { };
              # Whether the configuration, nested in the configuration
              # the checks are gathered at, declares stages, which are
              # declared where the checks are gathered.
              staged = node.namePath != [ ] && (node.manifest.checkStages or { }) != { };
            in
            builtins.concatMap (
              system:
              builtins.concatMap (
                checkName:
                let
                  check = recorded.${system}.${checkName};
                  # The path of the check with its systems, which a
                  # refusal prints. Its name is read from the path
                  # without them.
                  pathWithSystems = node.namePath ++ [
                    {
                      type = "check";
                      name = checkName;
                    }
                  ];
                in
                if check.enable then
                  [
                    {
                      inherit
                        system
                        check
                        checkName
                        staged
                        ;
                      inherit (node) namePath;
                      inherit pathWithSystems;
                      path = builtins.filter (segment: segment.type != "system") pathWithSystems;
                    }
                  ]
                else
                  [ ]
              ) (builtins.attrNames recorded.${system})
            ) (builtins.attrNames recorded)
          ) nodes;
          validated =
            entry:
            let
              category = entry.check.category;
              declared = categories.${category};
            in
            if entry.staged then
              throw ''
                caisson: the check `${entry.checkName}` belongs to the configuration at
                ${showNamePath entry.namePath}, which declares stages of checks
                (`caisson.checkStages`). Stages are declared at the configuration the
                checks are gathered at, the caisson top. Declare them there.
              ''
            else if categories ? ${category} then
              # A category declared with different properties fails
              # here, so each check of the category fails with it.
              builtins.seq declared.description (
                builtins.seq declared.volatile (entry // { inherit (declared) volatile; })
              )
            else
              throw ''
                caisson: the check `${entry.checkName}` of the configuration at ${showNamePath entry.namePath},
                declared at ${showCode entry.check.code}, names the category `${category}`, which no
                configuration declares. Declare it in `caisson.checkCategories.${category}`, or name
                a declared category: ${builtins.concatStringsSep ", " (builtins.attrNames categories)}.
              '';
          named = namedByPath entries;
          publishFor =
            system:
            builtins.listToAttrs (
              builtins.map
                (item: {
                  inherit (item) name;
                  value = validated item.entry;
                })
                (
                  refuseShared "checks" "checks.${system}" (builtins.filter (item: item.entry.system == system) named)
                )
            );
        in
        genAttrs systems publishFor;

      # The checks gathered at the configuration of `manifest`
      # (`gatheredChecksOf`), as derivations by system and then name:
      # `checks` of the outputs of the configuration, which a caisson
      # top publishes.
      checksOf =
        manifest:
        builtins.mapAttrs (_: builtins.mapAttrs (_: entry: entry.check.derivation)) (
          gatheredChecksOf manifest
        );

      # The `checks` output of a caisson top, by system and then name:
      # the gathered checks `caisson.exportedChecks` selected
      # (`gathered`) beside the checks the configurations nested in the
      # caisson top publish in
      # `checks` through their `exportsTo` (`published`). A name in both
      # is refused.
      checksOutputOf =
        { gathered, published }:
        genAttrs (unique (builtins.attrNames gathered ++ builtins.attrNames published)) (
          system:
          let
            fromGathering = gathered.${system} or { };
            fromExports = published.${system} or { };
            both = builtins.attrNames (builtins.intersectAttrs fromGathering fromExports);
          in
          if both != [ ] then
            throw ''
              caisson: checks.${system}: ${
                builtins.concatStringsSep ", " (builtins.map (name: "`${name}`") both)
              } is both a gathered check
              and a check a configuration publishes through its `exportsTo`. Rename the
              check or the configuration.
            ''
          else
            fromGathering // fromExports
        );

      # The system features a check demands of the machine that builds
      # it: the `requiredSystemFeatures` of its derivation, or, for the
      # run of a NixOS test, the features its `config.requiredFeatures`
      # turns on. The test framework builds the run with
      # `lib.lazyDerivation`, whose result carries a fixed set of
      # attributes and the `passthru` of the test, so the run has no
      # `requiredSystemFeatures` attribute. The `passthru` holds the
      # evaluated test as `config`, and its `requiredFeatures` is an
      # attribute set of booleans by feature, from which the framework
      # computes the `requiredSystemFeatures` of the derivation it builds.
      requiredFeaturesOf =
        derivation:
        if derivation ? requiredSystemFeatures then
          derivation.requiredSystemFeatures
        else if builtins.isAttrs (derivation.config or null) && derivation.config ? requiredFeatures then
          builtins.filter (feature: derivation.config.requiredFeatures.${feature}) (
            builtins.attrNames derivation.config.requiredFeatures
          )
        else
          [ ];

      # Whether a gathered check (`gatheredChecksOf`) is of a volatile
      # category. A check of a volatile category runs in a fixed-output
      # derivation (`lib.caisson.mkVolatileCheck`), and one whose
      # derivation has `drvAttrs` that declare no `outputHash` is
      # refused. The tools that act on volatility, such as `topside
      # check`, read it here, in the check record. The `checks` output
      # reads the category of a check (`gatheredChecksOf`) and not this
      # field, so it does not refuse such a check.
      volatileOf =
        entry:
        let
          derivation = entry.check.derivation;
        in
        if !entry.volatile then
          false
        else if builtins.isAttrs (derivation.drvAttrs or null) && derivation.drvAttrs ? outputHash then
          true
        else
          throw ''
            caisson: the check `${entry.checkName}` of the configuration at ${showNamePath entry.namePath},
            declared at ${showCode entry.check.code}, is of the volatile category
            `${entry.check.category}`, and its derivation is not a fixed-output derivation:
            its `drvAttrs` declare no `outputHash`. A check of a volatile category runs in a
            fixed-output derivation, which Nix lets reach the network, and its output is a
            pass marker. Build the derivation with `lib.caisson.mkVolatileCheck`, or name a
            category that is not volatile.
          '';

      # The check record of a caisson top, keyed as `checks` of its
      # outputs is, by system and then published name: for each check,
      # `name` and `system`, `from.namePath`, the path from the caisson
      # top to the configuration that declares the check by the names
      # declared, `from.check`, the name of the check in that
      # configuration, `category`, `description`, `volatile`, from the category,
      # `requiredFeatures` (`requiredFeaturesOf`), `code`, the
      # positions of the definitions that declare the check, and `top`.
      # For a check of a test caisson top that an entry of
      # `caisson.checks` declares with a `top`, `top` holds the name of
      # that entry as `name`, the name of the check in the test caisson
      # top as `check`, and the entry of the check record of the test
      # caisson top as `record`, null when the test caisson top publishes
      # no check record. For every other check `top` is null.
      #
      # The `volatile` field of a check of a volatile category is
      # refused when the derivation of the check is not a fixed-output
      # derivation (`volatileOf`).
      checkRecordOf =
        manifest:
        builtins.mapAttrs (
          system:
          builtins.mapAttrs (
            name: entry: {
              inherit name system;
              from = {
                inherit (entry) namePath;
                check = entry.checkName;
              };
              inherit (entry.check)
                category
                description
                code
                top
                ;
              volatile = volatileOf entry;
              requiredFeatures = requiredFeaturesOf entry.check.derivation;
            }
          )
        ) (gatheredChecksOf manifest);

      # The entry of a configuration that is exported under `prefix`,
      # whose last segment holds the name it is exported under: the
      # output attribute set and the value its `exportsTo` gives, and
      # its path, on which the name its `exportsTo` gives, where it
      # gives one, stands in place of that name.
      #
      # The entry also carries what the export record of the caisson top holds
      # for it (`recordOf`): `namePath`, its path by the attribute names
      # of the configurations, which is its address under
      # the `children` of the manifests from here; `notes`, the
      # sentence `exportsTo` writes for the name it gives, when it
      # writes a sentence, and then the notes of `level`; and `code`,
      # the positions of what transformed it, those of `level` and then
      # the position of `exportsTo`. `level` is what the configuration
      # that holds this configuration adds for the integration of this
      # configuration: its `exportNote`, as a list, and the files that
      # define its `exported`.
      entryOf =
        level: declared: prefix: manifest: exportsTo:
        let
          leaf = last prefix;
          named =
            if exportsTo ? name then
              exportsTo.name {
                inherit (leaf) name;
                inherit manifest;
              }
            else
              { value = leaf.name; };
        in
        {
          inherit manifest;
          inherit (exportsTo) attrset;
          single = exportsTo.single or false;
          bySystem = exportsTo.bySystem or false;
          system = manifest.system or null;
          value = exportsTo.value manifest;
          path = init prefix ++ [
            (
              leaf
              // {
                name =
                  if hasInfix "/" named.value then
                    throw ''
                      ${exportsTo.attrset}: the configuration at ${showPath prefix} is
                      named `${named.value}`, and a published name may not contain
                      `/`, which separates the parts of a name.
                    ''
                  else
                    named.value;
              }
            )
          ];
          namePath = declared;
          notes = (if named ? description then [ named.description ] else [ ]) ++ level.notes;
          code =
            level.code
            ++ (if (manifest.exportsToPosition or null) == null then [ ] else [ manifest.exportsToPosition ]);
        }
        // (if named ? description then { inherit (named) description; } else { });

      # A published name, from the segments `caisson-core.elide` keeps
      # of a path: the segments in path order, separated by `/`. Every
      # name caisson publishes is written here.
      displayName = builtins.concatStringsSep "/";

      # What `caisson.exported.<integration>` selects of the
      # configurations a configuration declares under
      # `caisson.children.<integration>`, by the name each is
      # exported under. `option` is the option `caisson.exported.<integration>`, `manifest`
      # the manifest of the configuration that declares it, and
      # `configurations` the value of `caisson.children.<integration>`.
      # Each definition of the selector is applied to the configurations
      # and must return an attribute set whose values are among them: a
      # manifest, a deferred entry, or the evaluation results by system
      # of a configuration declared there. Anything else is refused,
      # with the option, the configuration that declares it, the file
      # of the definition, the name, and what the selector returned.
      # The names of the selected configurations are part of the output
      # names, so the refusal fails every output of the caisson top.
      exportedSelectionOf =
        {
          integration,
          manifest,
          option,
          configurations,
        }:
        let
          selector = "`caisson.exported.${integration}`";
          declaring = "the ${manifest.type} configuration ${
            if manifest ? name then "`${toString manifest.name}`" else "at the caisson top"
          }";
          declared = "`caisson.children.${integration}`";
          isEvaluations =
            value:
            builtins.isAttrs value && !(value ? _type) && builtins.all isManifest (builtins.attrValues value);
          # The name a configuration is declared under, read from what
          # the option `caisson.children.<integration>` finalized it into, or null for a
          # value that is not a configuration. The evaluation results of
          # a configuration with no system in force are empty and carry
          # no name.
          nameOf =
            value:
            if isManifest value || final.caisson-core.isDeferred value then
              value.name or null
            else if isEvaluations value then
              let
                names = final.unique (
                  builtins.map (evaluation: evaluation.name or null) (builtins.attrValues value)
                );
              in
              if names == [ ] then
                ""
              else if builtins.length names == 1 then
                builtins.head names
              else
                null
            else
              null;
          # What tells a configuration apart from another configuration
          # of the same name: the types and names on its path from the
          # caisson top for a manifest, that path for each evaluation
          # result of the evaluation results by system, and the type,
          # the name, and the path of the parent for a deferred entry.
          identityOf =
            value:
            if isManifest value then
              final.caisson-core.namePathOf value
            else if final.caisson-core.isDeferred value then
              {
                inherit (value) type name;
                parent = final.caisson-core.namePathOf value.parent;
              }
            else
              builtins.mapAttrs (_: final.caisson-core.namePathOf) value;
          # A value is declared when it is the configuration declared
          # under its name. A configuration of another integration, or
          # one nested elsewhere, with the same name is not. The empty
          # evaluation results by system of a configuration with no
          # system in force carry no name, and an empty attribute set
          # is declared where such a configuration is declared.
          isDeclared =
            value:
            let
              name = nameOf value;
            in
            if isEvaluations value && value == { } then
              builtins.any (configuration: isEvaluations configuration && configuration == { }) (
                builtins.attrValues configurations
              )
            else
              name != null
              && name != ""
              && configurations ? ${name}
              && identityOf value == identityOf configurations.${name};
          # Where a configuration is nested, from the caisson top.
          pathOf =
            value:
            showNamePath (
              if final.caisson-core.isDeferred value then
                final.caisson-core.namePathOf value.parent
                ++ [
                  {
                    inherit (value) type name;
                  }
                ]
              else
                final.caisson-core.namePathOf value
            );
          # The systems of the evaluation results by system `value` that
          # are evaluation results of the configuration declared as
          # `name`, and the evaluation results of the others.
          systemsOf =
            name: value:
            let
              own = configurations.${name};
              isOwn =
                system:
                isEvaluations own
                && own ? ${system}
                && final.caisson-core.namePathOf value.${system} == final.caisson-core.namePathOf own.${system};
            in
            final.partition isOwn (builtins.attrNames value);
          describe =
            value:
            let
              type = builtins.typeOf value;
              scalar = text: "${text} (${builtins.toJSON value})";
            in
            if type == "int" then
              scalar "an integer"
            else if type == "float" then
              scalar "a float"
            else if type == "bool" then
              scalar "a Boolean"
            else if type == "string" then
              scalar "a string"
            else if type == "null" then
              "null"
            else if type == "path" then
              "the path ${toString value}"
            else if type == "list" then
              "a list"
            else if type == "lambda" || value ? __functor then
              "a function"
            else if isManifest value || final.caisson-core.isDeferred value then
              let
                name = value.name or null;
                type = value.type or "unknown";
              in
              if type == integration && name != null && configurations ? ${name} then
                "the ${type} configuration `${toString name}` nested at ${pathOf value}, not the configuration declared as `${toString name}` in ${declared}"
              else
                "the ${type} configuration `${
                  toString (value.name or "(unnamed)")
                }`, which is not declared in ${declared}"
            else if isEvaluations value then
              let
                name = nameOf value;
                types = builtins.concatStringsSep " and " (
                  final.unique (builtins.map (evaluation: evaluation.type or "unknown") (builtins.attrValues value))
                );
                systems = systemsOf name value;
                own = configurations.${name};
              in
              if value == { } then
                "an empty attribute set, which is not one of the configurations declared in ${declared}"
              else if name == null then
                "the evaluation results by system of more than one configuration"
              else if types == integration && configurations ? ${name} && systems.wrong == [ ] then
                "a part of the ${types} configuration declared as `${toString name}` in ${declared}, its evaluation results for ${builtins.concatStringsSep ", " systems.right} of its systems ${builtins.concatStringsSep ", " (builtins.attrNames own)}"
              else if types == integration && configurations ? ${name} then
                let
                  system = builtins.head systems.wrong;
                in
                "the evaluation results by system of the ${types} configuration `${toString name}` whose result for ${system} is nested at ${pathOf value.${system}}, not the configuration declared as `${toString name}` in ${declared}"
              else
                "the evaluation results by system of the ${types} configuration `${toString name}`, which is not declared in ${declared}"
            else
              "an attribute set that is not a configuration";
          check =
            definition:
            let
              result = definition.value configurations;
              where = "${selector} of ${declaring}, defined in ${definitionFileOf definition.file},";
              refused = builtins.filter (name: !(isDeclared result.${name})) (builtins.attrNames result);
              first = builtins.head refused;
            in
            if !(builtins.isAttrs result) then
              throw ''
                ${where}
                returns ${describe result}, where an attribute set of configurations
                is expected. The selector receives ${declared} and returns the
                configurations to export, by the name each is exported under.
              ''
            else if refused != [ ] then
              throw ''
                ${where}
                returns `${first}` as ${describe result.${first}}, where one of the
                configurations of ${declared} is expected. Each value the selector
                returns is a configuration it receives, under the name it is
                exported under.
              ''
            else
              true;
        in
        if builtins.all check option.definitionsWithLocations then option.value configurations else { };

      # The entries a configuration exports to its parent for the
      # configurations nested in it: for each, its
      # manifest, the output attribute set it is published under, the
      # value published, and its path from here, a list of
      # `{ type, name }` segments. An evaluation result of a configuration
      # evaluated per system has its system above its name on the
      # path. `selected`
      # is what each integration's `exported` selected, by integration
      # and then name, each value a manifest or the evaluation results of a
      # configuration by system. A configuration whose manifest
      # records `exportsTo` is an entry, made here, where the name it
      # is exported under is known, from what the manifest records;
      # and every configuration contributes the entries it exports
      # in turn, with its segments in front. An entry carries all a
      # caisson top needs to publish it.
      #
      # `levels` is what this configuration adds, by integration, to
      # the entries of the configurations of that integration it passes
      # up, nested configurations included: `notes`, its `exportNote` as a list,
      # and `code`, the positions of the definitions of its `exported`.
      # The segments of `namePath` carry the attribute names of the
      # configurations, which a parent's `exported` may have
      # changed on `path`.
      entriesOf =
        levels: selected:
        builtins.concatMap (
          integration:
          builtins.concatMap (
            name:
            let
              finalized = selected.${integration}.${name};
              level =
                levels.${integration} or {
                  notes = [ ];
                  code = [ ];
                };
              segmentOf = name: {
                type = integration;
                inherit name;
              };
              systemSegment = system: {
                type = "system";
                name = system;
              };
              evaluations =
                if isManifest finalized || final.caisson-core.isDeferred finalized then
                  [
                    {
                      prefix = [ (segmentOf name) ];
                      declared = [ (segmentOf finalized.name) ];
                      manifest = finalized;
                    }
                  ]
                else
                  builtins.map (system: {
                    prefix = [
                      (systemSegment system)
                      (segmentOf name)
                    ];
                    declared = [
                      (systemSegment system)
                      (segmentOf finalized.${system}.name)
                    ];
                    manifest = finalized.${system};
                  }) (builtins.attrNames finalized);
            in
            builtins.concatMap (
              {
                prefix,
                declared,
                manifest,
              }:
              builtins.map (entryOf level declared prefix manifest) (exportsOf manifest)
              # The entry of a deferred child is published as its
              # `exportsTo` says, and none of its child configurations is
              # evaluated at flake time, so it exports nothing else to its
              # parent.
              ++ (
                if final.caisson-core.isDeferred manifest then
                  [ ]
                else
                  builtins.map (
                    entry:
                    entry
                    // {
                      path = prefix ++ entry.path;
                      namePath = declared ++ entry.namePath;
                      notes = entry.notes ++ level.notes;
                      code = entry.code ++ level.code;
                    }
                  ) (manifest.outputs.exports.configurations or [ ])
              )
            ) evaluations
          ) (builtins.attrNames selected.${integration})
        ) (builtins.attrNames selected);

      # What a caisson top publishes of the entries exported to it, by
      # the output attribute set each entry carries and then name. The
      # caisson top reads nothing but the entries. Within an attribute set the names come from
      # `caisson-core.elide` over the paths: a name that is alone stays
      # bare, and names that collide gain the segments that tell them
      # apart. Entries that still share a name are refused, with their
      # paths.
      #
      # An output that holds a single value (`colmenaHive`) is the value
      # of the entry named for that output, `colmenaHive`, the entry
      # whose `exportsTo` says `single`. Any other entry for that output is refused, since the
      # output has no names to hold it under.
      #
      # An output whose entries' `exportsTo` says `bySystem` is keyed by
      # the system of each evaluation result first, as flakes key `packages`
      # and `formatter`: `<attrset>.<system>`, holding the entries
      # evaluated for that system, or the single value there. The
      # entries are named by the rules above over their paths without
      # the systems on them, from the entries of every system together,
      # so an entry has the same name under each system.
      publish = entries: publicationOf (entry: entry.value) entries;

      # The export record of a caisson top, keyed as `publish` keys the
      # outputs: for each name published, `from.namePath`, the path from
      # the caisson top to the manifest of the configuration by the
      # names declared, which is its address under the `children` of the
      # manifest of the caisson top; `notes`, the sentences each side that transformed the
      # configuration on the way up wrote, from the configuration up to
      # the caisson top; and `code`, the positions of that code, the
      # definitions of each `exported` and each integration's
      # `exportsTo`, in the same order.
      recordOf =
        entries:
        publicationOf (entry: {
          from.namePath = entry.namePath;
          inherit (entry) notes code;
        }) entries;

      # What `publish` and `recordOf` key by name, `of` of each entry.
      publicationOf =
        of: entries:
        let
          attrsets = unique (builtins.map (entry: entry.attrset) entries);
          publishIn =
            attrset:
            let
              members = builtins.filter (entry: entry.attrset == attrset) entries;
              keyed = builtins.filter (entry: entry.bySystem or false) members;
              systems = unique (builtins.map (entry: entry.system) keyed);
              # The entry named by its path without systems. A refusal
              # prints the path with them (`pathWithSystems`).
              withoutSystems =
                entry:
                entry
                // {
                  path = builtins.filter (segment: segment.type != "system") entry.path;
                  pathWithSystems = entry.path;
                };
            in
            if keyed == [ ] then
              publishMembers attrset (namedByPath members)
            else if builtins.length keyed != builtins.length members || builtins.elem null systems then
              throw ''
                ${attrset}: this output is keyed by system, and these configurations
                would be published there without a system:
                ${builtins.concatStringsSep "\n" (
                  builtins.map (entry: "  ${showPath entry.path}") (
                    builtins.filter (entry: !(entry.bySystem or false) || entry.system == null) members
                  )
                )}
              ''
            else
              let
                named = namedByPath (builtins.map withoutSystems keyed);
              in
              genAttrs systems (
                system:
                publishMembers "${attrset}.${system}" (builtins.filter (item: item.entry.system == system) named)
              );
          # The output attribute set `attrset` from `items`, its members
          # paired with their names (`namedByPath`).
          publishMembers =
            attrset: items:
            let
              members = builtins.map (item: item.entry) items;
              single = builtins.any (entry: entry.single or false) members;
              # A configuration with a single output is named for that
              # output.
              misnamed = builtins.filter (entry: (last entry.path).name != entry.attrset) members;
              singleName = (builtins.head members).attrset;
            in
            if single then
              if builtins.length members == 1 && misnamed == [ ] then
                of (builtins.head members)
              else
                throw ''
                  ${attrset}: this output holds a single value, the configuration
                  declared under the name `${singleName}`, but these configurations would
                  be published there:
                  ${builtins.concatStringsSep "\n" (builtins.map (entry: "  ${showEntryPath entry}") members)}
                ''
            else
              builtins.listToAttrs (
                builtins.map (item: {
                  inherit (item) name;
                  value = of item.entry;
                }) (refuseShared "configurations" attrset items)
              );
        in
        genAttrs attrsets publishIn;

      # Members paired with the names they are published under, as
      # `{ name, entry }`. Each member has a `path` of `{ type, name }`
      # segments without systems, and the names are
      # `caisson-core.elide` over the paths, written by `displayName`: a
      # name that is alone stays bare, and names that collide gain the
      # segments that tell them apart. For an output keyed by system the
      # members are those of every system, and `elide` runs once over
      # their paths with each path counted once, so a member evaluated
      # for several systems has the same name under each, and its name
      # gains a segment wherever a collision exists on any system.
      namedByPath =
        members:
        let
          keyOf = path: builtins.toJSON path;
          paths = unique (builtins.map (entry: entry.path) members);
          names = builtins.listToAttrs (
            zipListsWith (path: kept: {
              name = keyOf path;
              value = displayName kept;
            }) paths (final.caisson-core.elide paths)
          );
        in
        builtins.map (entry: {
          name = names.${keyOf entry.path};
          inherit entry;
        }) members;

      # `items`, the members of the output attribute set `attrset` paired
      # with their names (`namedByPath`), refused where members still
      # share a name, with their paths; `noun` says what the members are
      # in that error.
      refuseShared =
        noun: attrset: items:
        let
          names = builtins.map (item: item.name) items;
          clashing = builtins.filter (
            name: builtins.length (builtins.filter (other: other == name) names) > 1
          ) (unique names);
        in
        if clashing != [ ] then
          throw ''
            ${attrset}: these ${noun} would be published under the same
            name, `${builtins.head clashing}`:
            ${builtins.concatStringsSep "\n" (
              builtins.map (item: "  ${showEntryPath item.entry}") (
                builtins.filter (item: item.name == builtins.head clashing) items
              )
            )}
          ''
        else
          items;

      # The path of an entry as a refusal prints it: with the systems
      # on it, which its name is read without.
      showEntryPath = entry: showPath (entry.pathWithSystems or entry.path);

      # What a tool reads from a caisson top that is a configuration
      # evaluated per system, given its evaluation results by system. They
      # are named like anything published, by `caisson-core.elide` over
      # their paths; the caisson top is addressed by the file that returns
      # it, so the name of the caisson top is left out of each. Where that leaves a single
      # evaluation result with no name, the result is its value, the evaluated
      # configuration; otherwise it is the values by what is left of
      # each name.
      topValue =
        evaluations:
        let
          systems = builtins.attrNames evaluations;
          kept = final.caisson-core.elide (
            builtins.map (system: [
              {
                type = "system";
                name = system;
              }
              {
                inherit (evaluations.${system}) type;
                name = evaluations.${system}.name or "";
              }
            ]) systems
          );
          names = builtins.map (segments: displayName (init segments)) kept;
        in
        if names == [ "" ] then
          evaluations.${builtins.head systems}.value
        else
          builtins.listToAttrs (
            zipListsWith (name: system: {
              inherit name;
              inherit (evaluations.${system}) value;
            }) names systems
          );

      # What a tool reads from a caisson top that is an nvf, nixvim, or
      # nemacs configuration (`topValue`), each evaluated configuration
      # with the standalone activation of its profile as
      # `activationPackage` and the profile as `profile`
      # (`profileOf`), as those configurations are published where they
      # are nested.
      profileTopValue =
        evaluations:
        topValue (
          builtins.mapAttrs (
            _: evaluation:
            evaluation
            // {
              value = evaluation.value // {
                activationPackage = evaluation.outputs.standaloneActivationPackage;
                inherit (evaluation.outputs) profile;
              };
            }
          ) evaluations
        );

      # An integration that evaluates a class another integration
      # owns, declared: `over` is the owning integration, reached
      # through the lib (`final.caisson.nixos`), and the class and its
      # registration form belong to that integration; the entry points
      # build on the composition that integration publishes, so the
      # evaluators cannot express different configurations from the
      # same arguments. The result is the value of `lib.caisson.<name>`:
      # the entry points, the `class` and the `types` of the owner,
      # `mkTopConfiguration` where `top` is given, built from `top` and
      # the `mkConfiguration` given here, and `extra`. It holds no
      # `mkModule` and no class declaration.
      mkAltIntegration =
        {
          over,
          mkConfiguration,
          mkConfigurationWithEcosystemArgs,
          # As for `mkIntegration`.
          top ? null,
          extra ? { },
        }:
        assert builtins.isAttrs over && over ? mkModule;
        {
          inherit mkConfiguration mkConfigurationWithEcosystemArgs;
          # Its modules are of the class of the owner, and its
          # configurations are configurations of the owner.
          inherit (over) class types;
        }
        // (if top == null then { } else { mkTopConfiguration = topConfiguration top mkConfiguration; })
        // extra;

    in
    {
      # The option types the core module of caisson declares its
      # options with (modules/generic/caisson/types.nix), built on the
      # library of nixpkgs in this library. caisson-core is written on
      # builtins alone, and an option type is built on the library of
      # nixpkgs, so caisson adds the types to the namespace of
      # caisson-core here, beside the manifests they type.
      caisson-core = (prev.caisson-core or { }) // {
        types = import ../../modules/generic/caisson/types.nix { lib = final; };
      };

      caisson = (prev.caisson or { }) // {
        integrations = ((prev.caisson or { }).integrations or { }) // {
          inherit
            checkDeclarationsOf
            checkRecordOf
            checksOf
            checksOutputOf
            childrenOf
            deferOptionCheck
            deferOptionCheckFollowing
            deferOptionCheckOf
            deferOptionCheckBeside
            pkgSetPlaceholder
            pkgSetPlaceholderWithLib
            pkgsArgumentModule
            modulesOverPkgSetPlaceholder
            moduleOverPkgSetPlaceholder
            isCaissonTop
            uncheckedModule
            refusalModule
            refusalModuleRaising
            isRefusalModule
            raiseRefusal
            definitionCodeOf
            definitionFileOf
            definitionPositionOf
            showCode
            displayName
            declarationEventsOf
            ecosystemUnit
            inEcosystem
            exportedSelectionOf
            entriesOf
            positionAt
            positionOf
            projectOfFile
            configurationsModuleFor
            integrationsOfLib
            configurationsModuleOfLib
            configurationClasses
            integrationsIn
            integrationsDeclaringIn
            nearestOf
            belongsHere
            recordOf
            activatingAncestorOf
            profilesSetBySystemConfiguration
            systemConfigurationActivation
            markerFileName
            markerOf
            activatedByOf
            checkedAncestorsOf
            activatedApartOf
            checksMarkerOf
            driftCheckOf
            standaloneActivationOf
            safeName
            profileOf
            profileTopValue
            profilesActivatedBy
            profileClashAssertionOf
            profileFontDirsOf
            profileFontsConfOf
            mkEvaluation
            ecosystemSpecialArgsOf
            ecosystemArgsBeside
            publish
            topValue
            resolveEcosystemSrc
            ecosystemSrcRefusalOf
            selectedEcosystemSrc
            flakeSourceOf
            ecosystemAccountOf
            pkgSetAccountOf
            namespacesOf
            mkIntegration
            mkAltIntegration
            typesOf
            typeOfFinalized
            frameworkModules
            configModuleOf
            inlineModuleFile
            showDefinitionFile
            caissonModule
            mkModuleConfiguration
            moduleImportsOf
            selectionAccountOf
            showPath
            pkgSetOf
            pkgSetsForSystem
            ;
          coreModules = select "core";
          defaultModuleImports = select "default";
        };
      };
    };

}
