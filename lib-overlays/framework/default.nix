# SPDX-License-Identifier: MIT
#
# What a flake that uses caisson calls to compose its library and to
# register its modules, overlays and configurations, under
# `lib.caisson`: `mkLib`, `mkModules`, `mkLibOverlays`, the registries,
# the manifests. With these a flake writes `lib.caisson.<name>` for
# everything it calls and does not have to write `caisson-core`.
#
# caisson-core supplies the machinery. This overlay publishes the part
# of it that a flake calls, under `lib.caisson`, each name being the
# value of the same name under `lib.caisson-core` in the same library.
# The registries are the exception: caisson-core keeps them in the
# manifest of the library, and `lib.caisson.modules`,
# `lib.caisson.configs`, `lib.caisson.libOverlays`,
# `lib.caisson.pkgOverlays`, `lib.caisson.evalDataDirs` and
# `lib.caisson.sourceDirs` read them from there. So does
# `lib.caisson.dependencies`, the pinned source trees the library was built
# from, which a registered file reads through its `closure-lib`. The rest of
# `lib.caisson-core` is what integrations and caisson itself are
# written on.
#
# `mkLib` is the exception to "the same value": it is the `mkLib` of
# caisson-core with one thing added. Several of its arguments are
# functions of a library that is still being built (`libOverlays`
# receives a library that holds caisson-core alone, before any overlay
# of caisson is composed). `lib.caisson.mkLib` hands each of those
# functions its library with these names under `lib.caisson`, so every
# argument is written the same way:
#
#   lib = caisson.lib.caisson.mkLib {
#     dependencies = caisson.lib.caisson.pins.flake inputs;
#     root = caisson.lib.caisson.roots.flake inputs ./.;
#     projects = dependencies: { inherit (dependencies) caisson; };
#     modules = lib: lib.caisson.mkModules ./modules;
#     libOverlays = lib: lib.caisson.mkLibOverlays ./lib-overlays;
#   };
#
# `conventions` (conventions.nix) gives those functions for the
# directories under the path of a root, whatever pins it, and a
# `pkgSets` that declares a package config for each configuration
# under configs/nixpkgs. `lib.caisson.mkLib` takes it as `conventions`
# where a call gives a root with a path and leaves `conventions` out,
# and calls it with `root.path`. A call turns that off with
# `conventions = null`, and a call with no root gets no `conventions`.
# `lib.caisson.mkLib` hands the functions it returns their library as
# it hands those of the call, and gives the package config `default`
# where neither declares one. Where the composition registers
# packages (`packages`, or the packages/ directory `conventions`
# reads), it registers the overlay `lib.caisson.nixpkgs.packagesOverlay`
# assembles from them as the package overlay `default`, beside the
# package overlays the call or `conventions` registers; an entry
# `default` of theirs wins. `lib.caisson.root` is the root of the
# library, as its manifest records it, so an argument that extends a
# registry reads `lib.caisson.root.path`.
#
# It imports nothing and uses builtins only.
{ ... }:
let

  # What caisson holds itself, bound to no library: the readers of pin
  # files, which hand `mkLib` its `dependencies`, the root readers, which
  # hand it its `root`, the functions that evaluate a flake from source
  # over inputs supplied by hand, which a flake uses to check
  # consumer-style flakes, and the function that realizes resolved
  # inputs, for a tool that evaluates a flake inside a build sandbox.
  pins = builtins.import ./pins;
  roots = builtins.import ./roots.nix;
  callFlake = builtins.import ./call-flake.nix;
  callConsumerFlake = builtins.import ./call-consumer-flake.nix;
  realizeInputs = builtins.import ./realize-inputs.nix;
  conventions = builtins.import ./conventions.nix;

  # The names under `lib.caisson`: those above, and the rest read
  # from `lib.caisson-core`. Each is read when it is used, so a library
  # that lacks one fails for that name alone.
  namesIn = lib: {
    inherit
      pins
      roots
      callFlake
      callConsumerFlake
      realizeInputs
      ;
    inherit (lib.caisson-core)
      # making entries, and reading them from directories
      mkModule
      mkModules
      mkLibOverlay
      mkLibOverlays
      mkPkgOverlay
      mkPkgOverlays
      mkEvalDataDir
      mkEvalDataDirs
      mkSourceDir
      mkSourceDirs
      importApply
      pkgOverlaysFor
      # the package entries of the `packages` registry
      mkPackage
      mkPackages
      mkShardedPackages
      # the manifests, which are records, and `manifestOf`, which
      # reads one; each replaces what an earlier overlay put under
      # its name
      libManifest
      pkgsManifest
      evalManifest
      manifestOf
      # what an integration written outside caisson uses
      finalizeTop
      elide
      ecosystemSrc
      ;
    mkLib = mkLibIn lib;
    # the arguments of a mkLib call that the layout settles
    conventions = conventions lib.caisson-core.defaultDirs;
    # the pinned source trees the library was built from, null in a
    # library that no mkLib built; a record of the manifest, which
    # replaces what an earlier overlay put under its name
    dependencies = (lib.caisson-core.libManifest or { }).dependencies or null;
    # the root of the library, null in a library with no root or that
    # no mkLib built
    root = (lib.caisson-core.libManifest or { }).root or null;
    # the registries, views of the manifest, which replace what an
    # earlier overlay put under their names
    modules = keyedModules lib (registryIn lib "modules");
    configs = knownConfigs lib (keyedConfigs lib (registryIn lib "configs"));
    libOverlays = registryIn lib "libOverlays";
    pkgOverlays = registryIn lib "pkgOverlays";
    evalDataDirs = registryIn lib "evalDataDirs";
    sourceDirs = registryIn lib "sourceDirs";
  };

  # The module registry as a selection reads it: each module wrapped
  # in two modules, one inside the other, the inner one importing the
  # module.
  #
  # The outer module is keyed `modules.<class>.<name>@<project>`: the
  # name of the entry in the registry being read and the project that
  # registered it. A registry names an entry of a listed project
  # `<project>/<name>`, and the registry of that project names the
  # same entry `<name>`. The outer key tells which registry entry a
  # module of a configuration is, as the registry it was read from
  # names it, for the `declaration` events of the configuration
  # (`lib.caisson.integrations.declarationEventsOf`). The selection
  # record of the configuration names the entry as the registry of the
  # library of the configuration names it
  # (`lib.caisson.integrations.selectionAccountOf`),
  # and finds that entry by the inner key.
  #
  # The inner module is keyed `registered.modules.<class>.<name>@<project>`,
  # with the name the entry has in the registry of the project that
  # registered it (`originOf`). So the inner key is the same whichever
  # registry a configuration reads the entry from. The entries of
  # caisson are an example: caisson registers `default`, a flake that
  # lists caisson reads it as `caisson/default`, and an integration
  # reads it as `default` from the library of caisson. A flake that
  # lists a flake that exports `caisson/default` reads the same entry
  # as `<that flake>/caisson/default`, with the same inner key.
  #
  # A project exports the inner module of each entry it exports
  # (`caisson.modules.<class>.exported`), so an exported entry carries
  # its inner key. The inner module of an entry from a listed project is
  # the module that entry carries, found under the modules that the
  # option holding the exports wraps it in (`carriedOf`). It keeps its
  # key under any name a project exports it as. An entry that carries
  # no inner module, from a project that exports none, gets a key from
  # its name (`originOf`).
  #
  # The module system imports the modules that share a key once, at any
  # depth of the imports. An entry that a configuration selects twice,
  # from one registry or from two, is therefore imported once. Entries
  # of the same name that different projects register stay apart, since
  # their projects differ. `mkLib` refuses to list two projects that
  # would key their modules by the same project, unless they come from
  # the same source, and a listed project that would key its modules
  # by the name of the composition. The project of an inner key
  # therefore names one project among those a library lists.
  keyedModules =
    lib:
    let
      manifestOf = lib.caisson-core.manifestOf;
      manifest = lib.caisson-core.libManifest or { };
      # The project that registered the entry `name` of `class` and the
      # name of the entry in the registry of that project. `manifest` is
      # the manifest of a library or a configuration whose registry
      # holds the entry, and `listedAs` is the name the reader lists
      # that project under in `projects`, null for the library being
      # read. The manifest records, by class and name, the project an
      # entry came from (`moduleProjects`), null for an entry it
      # registers itself, and the projects it lists (`projects`). An
      # entry from a project `<project>/<name>` is the entry `<name>` of
      # that project, and the project it re-exports from is read the
      # same way. An entry the project registers itself is its own, and
      # its project is the name the manifest declares, or `listedAs`
      # where it declares none. A project with no manifest, or whose
      # manifest holds no entry of that name, registered the entry
      # itself.
      originOf =
        {
          manifest,
          listedAs,
          class,
          name,
        }:
        let
          own = {
            project =
              if manifest != null && manifest ? name then
                manifest.name
              else if listedAs != null then
                listedAs
              else
                "";
            inherit name;
          };
          held = manifest != null && (manifest.modules or { }) ? ${class}.${name};
          from = if held then (manifest.moduleProjects or { }).${class}.${name} or null else null;
          prefix = "${from}/";
          length = builtins.stringLength prefix;
        in
        if from == null || builtins.substring 0 length name != prefix then
          own
        else
          originOf {
            manifest = manifestOf ((manifest.projects or { }).${from} or null);
            listedAs = from;
            inherit class;
            name = builtins.substring length (builtins.stringLength name - length) name;
          };
      # The inner module that `module` carries, null where it carries
      # none. The option that holds the exports of a project wraps each
      # module it holds in modules of the form `{ _file; imports; }`
      # with one import, and an option that holds such a module wraps it
      # again. The inner module is under those wrappers, with a key that
      # starts with `registered.modules.`.
      carriedOf =
        module:
        let
          key = module.key or null;
          imported = module.imports or [ ];
          others = builtins.removeAttrs module [
            "_file"
            "imports"
          ];
        in
        if !builtins.isAttrs module then
          null
        else if builtins.isString key then
          if builtins.substring 0 19 key == "registered.modules." then module else null
        else if others == { } && builtins.isList imported && builtins.length imported == 1 then
          carriedOf (builtins.head imported)
        else
          null;
    in
    builtins.mapAttrs (
      class:
      builtins.mapAttrs (
        name: module:
        let
          carried = carriedOf module;
          origin = originOf {
            inherit manifest;
            listedAs = null;
            inherit class name;
          };
          # The name and the project of the inner key that `module`
          # carries. A project name holds no `@`, so the project is what
          # follows the last `@` of the key.
          carriedParts = builtins.match "registered\\.modules\\.[^.]+\\.(.*)@([^@]*)" carried.key;
          carriedName = builtins.elemAt carriedParts 0;
          carriedProject = builtins.elemAt carriedParts 1;
          # A project that declares no name keys the entries it registers
          # with an empty project. Such an inner module is keyed again
          # with the project of the entry as this library reads it
          # (`originOf`), so the entries of two such projects stay apart.
          # `mkLib` refuses a listed project that declares no name,
          # listed under a name that another listed project declares or
          # that names the composition, as it refuses two projects that
          # declare one name. An error that reading the entry raises
          # names the entry and the project that registered it.
          inner = builtins.addErrorContext "while reading the module `${name}` of the class `${class}`${
            if origin.project == "" then
              ""
            else if origin.name == name then
              ", which the project `${origin.project}` registers"
            else
              ", the module `${origin.name}` that the project `${origin.project}` registers"
          }" innerOf;
          innerOf =
            if carried == null then
              {
                key = "registered.modules.${class}.${origin.name}@${origin.project}";
                imports = [ module ];
              }
            else if carriedProject == "" then
              {
                key = "registered.modules.${class}.${carriedName}@${origin.project}";
                inherit (carried) imports;
              }
            else
              carried;
          project = builtins.head (builtins.match ".*@([^@]*)" inner.key);
        in
        {
          key = "modules.${class}.${name}@${project}";
          imports = [ inner ];
        }
      )
    );

  # The configuration registry as an integration reads it. The registry
  # is keyed by integration and then name (`configs/<integration>/<name>`
  # on disk), because integrations share classes: nixos and nixos-minimal
  # both evaluate the class `nixos`, and a configuration written for
  # nixos-minimal declares the options that the base modules of nixos
  # would declare. Each configuration module is wrapped in a module that
  # imports it, keyed `configs.<integration>.<name>@<project>`, with the
  # class of the integration as its `_class`. The class is the `class`
  # of `lib.caisson.<integration>`, and the `_class` is null where the
  # library composes no integration of that name. The module system
  # refuses the wrapper in an evaluation of another class, and the
  # module type of the class refuses it as a definition
  # (`lib.caisson.<integration>.types.module`).
  #
  # The configurations of a registry are those of the flake that
  # registered them: mkLib takes no configuration from a listed project,
  # so a registry name is the name in the registering flake, and the
  # project is the name of the flake. The key is therefore the same in
  # every library that holds the entry, and a single module keys it. The
  # key names the registry entry in the `declaration` events of a
  # configuration, whether the configuration was taken by its name or a
  # configuration was given the entry as its `configModule`.
  keyedConfigs =
    lib:
    let
      project = (lib.caisson-core.libManifest or { }).name or "";
      classOf = integration: ((lib.caisson or { }).${integration} or { }).class or null;
    in
    builtins.mapAttrs (
      integration:
      builtins.mapAttrs (
        name: module: {
          key = "configs.${integration}.${name}@${project}";
          _class = classOf integration;
          imports = [ module ];
        }
      )
    );

  # The integrations of a library: the names under `lib.caisson` whose
  # value has the `class` and the `mkConfiguration` that `mkIntegration`
  # and `mkAltIntegration` publish. The registries are left out, since
  # reading `lib.caisson.configs` here would read the value being
  # checked.
  integrationsOf =
    lib:
    let
      caisson = lib.caisson or { };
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
          value = caisson.${name};
        in
        builtins.isAttrs value && value ? class && value ? mkConfiguration
      )
    ) (builtins.attrNames caisson);

  # The configuration registry, with each entry of a group that names
  # no integration of the library refused when it is read. The registry
  # is keyed by integration, and no configuration reads a group that
  # names none, so its configurations would drop out of the registry
  # unseen: a flake that still keeps `configs/flake/<name>` after the
  # registry moved to integration names would evaluate with no
  # flake-parts configuration. The group and its entries are listed, so
  # what reads none of them evaluates, and the check `registries`, which
  # reads every entry, fails. A configuration found by name in such a
  # group raises the error of its entry (`configModuleOf`). The error
  # names the group and, when the group is the class of integrations of
  # the library, the directories those integrations read
  # (`configs/flake` is the class of flake-parts, so the directory is
  # `configs/flake-parts`).
  knownConfigs =
    lib: registry:
    let
      caisson = lib.caisson or { };
      isIntegration =
        name:
        let
          value = caisson.${name} or null;
        in
        builtins.isAttrs value && value ? class && value ? mkConfiguration;
      unknown = builtins.filter (name: !isIntegration name) (builtins.attrNames registry);
      integrations = integrationsOf lib;
      ofClass = class: builtins.filter (name: caisson.${name}.class == class) integrations;
      directories =
        names: builtins.concatStringsSep " or " (builtins.map (name: "`configs/${name}`") names);
      explain =
        name:
        let
          candidates = ofClass name;
        in
        if candidates == [ ] then
          "`configs/${name}` names no integration of this library."
        else
          "`configs/${name}` names the class `${name}` rather than an integration; move it to ${directories candidates}.";
    in
    registry
    // builtins.listToAttrs (
      builtins.map (group: {
        name = group;
        value = builtins.mapAttrs (
          name: _:
          throw ''
            caisson: the registry of configurations is keyed by integration
            (`configs/<integration>/<name>`), and `configs/${group}/${name}` is in a group that names none.
            ${explain group}
            The integrations of this library are ${
              builtins.concatStringsSep ", " (builtins.map (name: "`${name}`") integrations)
            }.
          ''
        ) registry.${group};
      }) unknown
    );

  # A registry, read from the manifest of the library. A registry is
  # empty in a library that no mkLib built, and in a stage of the
  # library that does not hold it yet: the registered modules,
  # configurations, package overlays and data directories join the
  # manifest after the stage that the `modules` function receives.
  registryIn =
    lib: name:
    let
      manifest = lib.caisson-core.libManifest or null;
    in
    if manifest == null then { } else manifest.${name} or { };

  # The library a function argument of mkLib receives, with the names
  # under `caisson` beside whatever the stage already holds there.
  present = lib: lib // { caisson = namesIn lib // (lib.caisson or { }); };

  # The arguments of mkLib that are functions of a library being
  # built. One left out, null, or not a function is passed as given,
  # so the defaults and the errors of caisson-core stay as they are.
  libraryArguments = [
    "modules"
    "configs"
    "libOverlays"
    "libOverlayImports"
    "extraLibOverlayImports"
    "pkgOverlays"
    "evalDataDirs"
    "sourceDirs"
    "pkgSets"
  ];

  # The package configs of a composition. Where `pkgSets` is left out,
  # is null, or returns an empty attribute set, the composition has the package
  # config `default`, `lib.caisson.nixpkgs.mkConfiguration { }`: the
  # source resolved under the `nixpkgs` key, built for the systems of
  # the mkLib call, with the default selections of the `nixpkgsConfig`
  # class and of the package overlays. A composition that composes no
  # nixpkgs integration, resolves no `nixpkgs` source or declares no
  # `systems` has no package configs.
  withImpliedPkgSet =
    declared: lib:
    let
      sets = declared lib;
      nixpkgs = (lib.caisson or { }).nixpkgs or null;
    in
    if
      sets == { }
      && nixpkgs != null
      && lib.caisson-core.ecosystemSrc "nixpkgs" != null
      && (lib.caisson-core.libManifest.systems or null) != null
    then
      { default = nixpkgs.mkConfiguration { }; }
    else if builtins.isAttrs sets then
      builtins.mapAttrs (checkedPkgSet lib) sets
    else
      sets;

  # A package config is a configuration of the nixpkgs integration. An
  # entry of `pkgSets` that holds another integration as `type` is
  # refused before it is finalized, with its name and that integration.
  # A plain function of `{ name, parent }` holds no `type`, so its
  # integration is read from what finalizing it returns
  # (`lib.caisson.integrations.typeOfFinalized`). Anything else is
  # passed as given, for caisson-core to refuse.
  checkedPkgSet =
    lib: name: entry:
    let
      refusal =
        type:
        throw ''
          mkLib: `pkgSets.${name}` is a ${type} configuration. A package config is a
          configuration of the nixpkgs integration, as `lib.caisson.nixpkgs.mkConfiguration`
          returns it.
        '';
      typeOfFinalized = ((lib.caisson or { }).integrations or { }).typeOfFinalized or (_: null);
      isPlainConfiguration =
        builtins.isFunction entry
        &&
          builtins.functionArgs entry == {
            name = false;
            parent = false;
          };
    in
    if builtins.isAttrs entry && entry ? __functor && builtins.isString (entry.type or null) then
      if entry.type == "nixpkgs" then entry else refusal entry.type
    else if isPlainConfiguration then
      { name, parent }:
      let
        finalized = entry { inherit name parent; };
        type = typeOfFinalized finalized;
      in
      if type == null || type == "nixpkgs" then finalized else refusal type
    else
      entry;

  # The library arguments of `set` that are functions, each handed its
  # library with the names under `caisson`. A name `set` does not hold
  # stays out, and a value that is not a function is passed as given.
  presentedArguments =
    set:
    set
    // builtins.listToAttrs (
      builtins.concatMap (
        name:
        if builtins.isFunction (set.${name} or null) then
          [
            {
              inherit name;
              value = given: set.${name} (present given);
            }
          ]
        else
          [ ]
      ) libraryArguments
    );

  # `pkgSets` as caisson-core takes it: a function gives the package
  # config `default` where it returns none, and anything else is passed
  # as given, so the errors of caisson-core stay as they are.
  impliedPkgSets =
    declared: if builtins.isFunction declared then withImpliedPkgSet declared else declared;

  # The package overlay entry the packages of a composition make: the
  # overlay `lib.caisson.nixpkgs.packagesOverlay` assembles from the
  # package entries of the manifest, registered as `default`. A
  # composition without packages gets none. The entries are read from
  # the manifest of the library the registry argument receives, and
  # the overlay from the library the entry closes over, the full lib.
  packagesOverlayEntry =
    lib:
    let
      entries = (lib.caisson-core.libManifest or { }).packages or [ ];
    in
    if entries == [ ] then
      { }
    else
      {
        default = lib.caisson-core.mkPkgOverlay (
          { closure-lib, ... }:
          {
            overlay =
              if ((closure-lib.caisson or { }).nixpkgs or { }) ? packagesOverlay then
                closure-lib.caisson.nixpkgs.packagesOverlay closure-lib.caisson-core.libManifest.packages
              else
                throw ''
                  mkLib: the project registers packages, and its library composes no nixpkgs
                  integration to place them in a package set. List caisson in `projects`, or select
                  the nixpkgs integration among the lib overlays.
                '';
          }
        );
      };

  # `pkgOverlays` as caisson-core takes it: a function gives the
  # entry of the packages under `default`, and the entries the function
  # returns win over it, as an argument the call gives wins. Anything
  # else is passed as given, so the errors of caisson-core stay as they
  # are.
  impliedPkgOverlays =
    declared:
    if builtins.isFunction declared then lib: packagesOverlayEntry lib // declared lib else declared;

  mkLibIn =
    lib: args:
    lib.caisson-core.mkLib (
      if !builtins.isAttrs args then
        args
      else
        let
          presented = presentedArguments args;
          root = args.root or null;
          # `conventions` as the call gives it. A call that leaves it
          # out and gives a root with a path gets
          # `lib.caisson.conventions`. A call with no root, or with a
          # root whose path is null, has no directory to read, and gets
          # no `conventions`. `conventions = null` gives none.
          given =
            if args ? conventions then
              args.conventions
            else if builtins.isAttrs root && (root.path or null) != null then
              lib.caisson.conventions
            else
              null;
          # `conventions` as caisson-core calls it: the functions it
          # returns are handed their library as those of the call are,
          # and its `pkgSets`, or no `pkgSets` where it gives none,
          # gives the package config `default` where it declares none.
          # Its `pkgOverlays`, or no `pkgOverlays` where it gives none,
          # holds the entry of the packages. A result that is not an
          # attribute set is passed as given, for caisson-core to
          # refuse.
          conventions =
            path:
            let
              result = given path;
              withNames = presentedArguments result;
            in
            if !builtins.isAttrs result then
              result
            else
              withNames
              // {
                pkgSets = impliedPkgSets (
                  if (withNames.pkgSets or null) == null then _: { } else withNames.pkgSets
                );
                pkgOverlays = impliedPkgOverlays (
                  if (withNames.pkgOverlays or null) == null then _: { } else withNames.pkgOverlays
                );
              };
          withConventions = builtins.isFunction given;
        in
        presented
        // (if withConventions then { inherit conventions; } else { })
        // (
          if (presented.pkgSets or null) != null then
            { pkgSets = impliedPkgSets presented.pkgSets; }
          else if withConventions then
            { }
          else
            { pkgSets = withImpliedPkgSet (_: { }); }
        )
        // (
          if (presented.pkgOverlays or null) != null then
            { pkgOverlays = impliedPkgOverlays presented.pkgOverlays; }
          else if withConventions then
            { }
          else
            { pkgOverlays = impliedPkgOverlays (_: { }); }
        )
    );

in
{
  imports = [ ];
  overlay =
    final: prev:
    let
      prevNs = prev.caisson or { };
    in
    {
      caisson =
        prevNs
        // namesIn final
        // {
          # The readers merge over what an earlier overlay put under
          # their names, so an overlay can add a reader.
          pins = (prevNs.pins or { }) // pins;
          roots = (prevNs.roots or { }) // roots;
        };
    };
}
