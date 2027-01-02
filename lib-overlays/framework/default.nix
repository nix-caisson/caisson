# SPDX-License-Identifier: MIT
#
# What a flake that uses caisson calls to compose its library and to
# register its modules, overlays and configurations, under
# `lib.caisson`: `mkLib`, `mkModules`, `mkLibOverlays`, the registries,
# the manifests. With these a flake writes `lib.caisson.<name>` for
# everything it calls and does not have to write `caisson-core`.
#
# caisson-core supplies the machinery. `lib.caisson` mirrors all of
# `lib.caisson-core`: each name of `lib.caisson-core` is a name of
# `lib.caisson`, and its value is the value of the same name under
# `lib.caisson-core` in the same library. caisson adds further names.
# The registries are among them: caisson-core keeps them in the
# library's manifest, and `lib.caisson.modules`,
# `lib.caisson.configs`, `lib.caisson.libOverlays`,
# `lib.caisson.pkgOverlays`, `lib.caisson.evalDataDirs` and
# `lib.caisson.sourceDirs` take them from there. So does
# `lib.caisson.dependencies`, the pinned source trees the library was built
# from, which a registered file gets through its `closure-lib`. This
# overlay writes nothing under `lib.caisson-core`.
#
# `mkLib` is the one shadow: `lib.caisson.mkLib` replaces caisson-core's
# mirrored `mkLib`. It calls that `mkLib` with the arguments the call
# gives. It adds a default for `conventions` where the call leaves
# `conventions` out, one for `pkgSets` where the call leaves
# `pkgSets` out and has no `conventions`, and one for `projects` where
# the call leaves `projects` out. Several of its arguments are
# functions of a library that is still being built (`libOverlays`
# receives a library that holds caisson-core alone, before any overlay
# of caisson is composed). `lib.caisson.mkLib` hands each of those
# functions its library with these names under `lib.caisson`, so every
# argument is written the same way:
#
#   lib = caisson.lib.caisson.mkLib {
#     dependencies = caisson.lib.caisson.pins.flake inputs;
#     root = caisson.lib.caisson.roots.flake inputs ./.;
#     modules = lib: lib.caisson.mkModules ./modules;
#     libOverlays = lib: lib.caisson.mkLibOverlays ./lib-overlays;
#   };
#
# `conventions` (conventions.nix) gives those functions for the
# directories under the path of a root, whatever pins it, and a
# `pkgSets` that declares a package config for each configuration
# under configs/nixpkgs, or the package config `default`
# (default-pkg-sets.nix) where that directory registers nothing.
# `lib.caisson.mkLib` takes it as `conventions`
# where a call gives a root with a path and leaves `conventions` out,
# and calls it with `root.path`. A call turns that off with
# `conventions = null`, and a call with no root gets no `conventions`.
# `lib.caisson.mkLib` hands the functions it returns their library as
# it hands those of the call. A call with no `conventions` that leaves
# `pkgSets` out gets the package config `default`. A call that leaves
# `projects` out lists caisson, the dependency named `caisson`. Where
# the composition registers packages (`packages`, or the packages/
# directory that `conventions` lists), `lib.caisson.mkLib` registers
# the overlay that `lib.caisson.nixpkgs.packagesOverlay` assembles from
# them as the package overlay `default`, beside the package overlays
# that the call or `conventions` registers. An entry `default` that
# the call or `conventions` registers wins.
# `lib.caisson.root` is the root of the
# library, as its manifest records it, so an argument that extends a
# registry uses `lib.caisson.root.path`.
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

  /**
    Applies `outputs` from the `flake.nix` in `src` to inputs given as
    values, and fetches nothing. The flake-parts integration
    instantiates flake-parts with it.

    `callFlake` builds `self` as a fixed point and adds the attributes
    `inputs`, `outputs`, `outPath`, and `_type`. It reads no lock file.
    Each input is a flake built with `callFlake`, or a source tree for
    an input with `flake = false`.

    The caisson test flakes that measure evaluation cost, under
    `tests/eval-weight/` and described under
    [`eval-weight.mkCheck`](lib-caisson.md#lib.caisson.eval-weight.mkCheck),
    call `callFlake` directly.

    # Inputs

    Takes an attribute set with these attributes:

    `src` (Path | String; _required_)

    : The directory that contains the `flake.nix`.

    `inputs` (AttrSet; default `{ }`)

    : The flake's inputs by name, each a flake or a source tree.

    `sourceInfo` (AttrSet; default `{ }`)

    : Attributes added to `self`, such as `lastModified` or `rev`, for
      a flake whose evaluation uses them.

    # Type

    ```
    callFlake ::
      {
        src :: Path | String;
        inputs? :: AttrSet;
        sourceInfo? :: AttrSet;
      }
      -> AttrSet
    ```

    # Examples

    ```nix
    lib.caisson.callFlake {
      src = ./tests/subject;
      inputs = { inherit (inputs) nixpkgs; };
    }
    ```
  */
  callFlake = builtins.import ./call-flake.nix;

  /**
    Evaluates a flake from its source, with inputs given by hand. A
    flake can check the flakes under its `tests/` this way. See
    [Testing](../testing.md).

    As in Nix, the flake has an input for each name that `inputs`
    declares and for each formal argument of `outputs` other than
    `self`. They resolve by name. `overrides` comes first, then
    `follows` chains through the other resolved inputs, then `pool`. An
    input declared with `follows = ""` is the flake itself, as in Nix.
    An input that does not resolve throws an error that names it. So
    does an input whose `follows` is not a string, and so do inputs
    whose follows paths form a cycle.

    `callConsumerFlake` passes the resolved inputs to
    [`callFlake`](#lib.caisson.callFlake), which builds `self` as a
    fixed point and adds the attributes `inputs`, `outputs`, `outPath`,
    and `_type`. Nothing is fetched. Lock files are not read, and
    `sourceInfo` attributes appear only when they are given.

    # Inputs

    Takes an attribute set with these attributes:

    `path` (Path | String; _required_)

    : The directory that contains the `flake.nix`.

    `pool` (AttrSet; default `{ }`)

    : Inputs that a flake input resolves to by its name, after
      `overrides` and `follows`.

    `overrides` (AttrSet; default `{ }`)

    : Inputs by name that take precedence over everything else. A name
      that the flake does not declare is ignored with a warning, as Nix
      warns of an `--override-input` that matches no input.

    `sourceInfo` (AttrSet; default `{ }`)

    : Attributes added to `self`, such as `lastModified` or `rev`.

    # Type

    ```
    callConsumerFlake ::
      {
        path :: Path | String;
        pool? :: AttrSet;
        overrides? :: AttrSet;
        sourceInfo? :: AttrSet;
      }
      -> AttrSet
    ```

    # Examples

    ```nix
    lib.caisson.callConsumerFlake {
      path = ./tests/consumer;
      pool = { inherit (inputs) nixpkgs flake-parts; };
      overrides.caisson = self;
    }
    ```
  */
  callConsumerFlake = builtins.import ./call-consumer-flake.nix;

  /**
    Gives the store path of each input of a flake, the inputs of its
    inputs included. A check that evaluates the flake inside a Nix
    build, such as a nix-unit check, needs these paths to have the
    inputs in its sandbox.

    `realizeInputs` takes flake inputs that Nix has already resolved.
    It makes sure that each input is present in the Nix store, and it
    returns the store path of each input. It does the same for the
    inputs of each input, and for the inputs of those, to any depth.
    "Realize" is the word Nix uses for making sure a store path is
    present, as in `nix-store --realise`.

    In the result, each input is named by the list of input names that
    leads to it, joined with `/`. The Nix flag `--override-input` takes
    names of that form. When inputs follow the same input, that input
    appears in the result once under each name that leads to it. The
    function leaves out `self`. An input that is a plain source tree
    has no inputs, and neither has a store path that the caller writes
    directly as a value.

    **The problem the function solves.** Some tools evaluate a flake
    from inside a Nix build. nix-unit does this when it runs as a flake
    check. The check is a derivation. Its builder runs nix-unit, and
    nix-unit evaluates the flake that contains the tests.

    Nix runs every builder in a sandbox. Inside the sandbox, the
    builder can access a path in the Nix store only when the derivation
    lists that path as a dependency. The rest of the store is hidden
    from the builder. The builder also has no network access.

    So when nix-unit evaluates the flake and the evaluation needs a
    flake input, the evaluation fails. Nix looks for the input in the
    store and does not find it, because the derivation did not list it.
    Nix then tries to download the input and cannot, because the
    builder has no network access. The check fails with the message
    `unable to download`.

    The lock file does not change this. The lock file tells Nix which
    revision of the input to use. It does not put a copy of that
    revision where the builder can access it.

    **How the problem is solved by hand.** nix-unit accepts the flag
    `--override-input <name> <store path>` for each input. The flag
    tells nix-unit to read the input from that store path and not to
    fetch it. The store path is also written in the command that the
    builder runs, so the derivation lists the store path as a
    dependency, and the builder can access it. The flake-parts module that
    nix-unit provides writes these flags from the `nix-unit.inputs`
    option, which is an attribute set of names and store paths.

    The inputs of an input need the same flag. Suppose a test composes
    caisson as a project. To do that, nix-unit has to evaluate the
    caisson flake. The caisson flake has inputs too, and caisson-core
    is among them. Nix looks for caisson-core, does not find it, and the
    check fails in the way described above. The flag for an input of an
    input names each input on the path:
    `--override-input caisson/caisson-core <store path>`.

    Writing these flags by hand means copying the list of inputs out of
    the caisson `flake.lock`, and keeping that copy up to date. If a
    name is missing from the copy, nothing reports it until the check
    runs and fails inside the sandbox. `realizeInputs` builds the whole
    set from the resolved inputs.

    **Which inputs to give the function.** Give the function the test
    flake's inputs, as the first example shows. The result then names
    each of the test flake's inputs and each of their inputs, so the
    test flake needs no `follows` to point its inputs' inputs back at
    inputs it already lists.

    To return the store path of an input, Nix has to fetch that input.
    The function therefore fetches every input it is given, and every
    input of those inputs, to any depth. It fetches an input even when
    no test uses it. For most test flakes that adds a few small
    sources.

    The cost is large when an input exists to gather many others. The
    unit test flake in caisson has an input of that kind, `deps`, which
    pins everything any caisson test uses. Given all of that test
    flake's inputs, the function fetches 24 sources where the unit tests
    use 6. In that case, give the function only the inputs that the
    tests evaluate as flakes, and list the other inputs directly, as
    the second example shows.

    An input that the test flake declares with `flake = false` has no
    inputs as far as the test flake is concerned. Give the function
    such an input as a source tree, and not as an evaluated flake, or
    the result will name inputs under it that nix-unit reports as
    matching nothing. See also [Testing](../testing.md#unit-tests).

    **Cycles.** An input can lead back to a flake whose inputs the
    function is already walking. A test flake that sets
    `sub.inputs.parent.follows = "";` makes `sub`'s `parent` input the
    test flake itself, and the test flake again has `sub` as an input.
    The function walks each input at most once along any path of names,
    and compares inputs by store path. The function leaves out a name
    whose input has the store path of an input whose inputs it is
    walking, and does not walk its inputs. It does the same for an
    input with the store path of `self` when the argument contains
    `self`. The input is already in the result
    under a shorter name, or it is `self`, which needs no flag. So
    `realizeInputs inputs` gives `sub` and no name under `sub/parent`.
    `realizeInputs { inherit (inputs) sub; }` has no `self`, so the
    function walks the test flake once, as `sub/parent`, and leaves out
    `sub/parent/sub`.

    # Inputs

    `inputs`

    : Flake inputs as Nix resolved them, such as the set that
      `outputs` receives.

    # Type

    ```
    realizeInputs :: AttrSet -> AttrsOf String
    ```

    # Examples

    ```nix
    nix-unit.inputs = lib.caisson.realizeInputs inputs;

    nix-unit.inputs =
      inputs // lib.caisson.realizeInputs { inherit (inputs) caisson; };

    lib.caisson.realizeInputs { inherit (inputs) caisson; }
    # => {
    #   "caisson" = "/nix/store/…-source";
    #   "caisson/caisson-core" = "/nix/store/…-source";
    #   "caisson/flake-parts" = "/nix/store/…-source";
    #   "caisson/flake-parts/nixpkgs-lib" = "/nix/store/…-source";
    #   "caisson/nixpkgs-lib" = "/nix/store/…-source";
    # }
    ```
  */
  realizeInputs = builtins.import ./realize-inputs.nix;

  conventions = builtins.import ./conventions.nix;
  defaultPkgSets = builtins.import ./default-pkg-sets.nix;

  # The default `projects`, which a `lib.caisson.mkLib` call that leaves
  # `projects` out gets: caisson, the dependency named `caisson`.
  # caisson-core takes the
  # names that `projects` returns before it forces their values, so the
  # name `caisson` is there whatever `dependencies` holds. Its value
  # throws where `dependencies` has no `caisson`, when the library forces
  # the project.
  defaultProjects = dependencies: {
    caisson =
      dependencies.caisson or (throw ''
        caisson: this `lib.caisson.mkLib` call leaves `projects` out, so it lists
        caisson, the dependency named `caisson`, and `dependencies` has no `caisson`.
        Pass `projects`, or pin caisson under the name `caisson`.
      '');
  };

  # Every name of `lib.caisson-core`, under the same name, each value
  # taken from `lib.caisson-core` of the same library when it is used.
  # The names are taken from the library too, so the names that each
  # stage's manifest overlay adds (`withManifests`,
  # `withEvaluation`) are mirrored, and the manifests a stage fills in
  # are the ones its mirror holds.
  mirrorOf = lib: builtins.mapAttrs (name: _: lib.caisson-core.${name}) (lib.caisson-core or { });

  # The names that caisson adds under `lib.caisson`, and its shadow of
  # `mkLib`, which replace the mirrored name.
  namesIn = lib: {
    inherit
      pins
      roots
      callFlake
      callConsumerFlake
      realizeInputs
      ;
    /**
      Builds a project's library. A project calls it once, in its
      `flake.nix` or `default.nix`, with its pinned dependencies and the
      directories to register files from. The library it returns contains the project's
      modules, configurations, overlays, and package sets. The outputs of
      the top configuration come from it. How `mkLib` composes the library is
      described in
      [Composing `lib`](../deep-dives/how-lib-is-composed.md).

      `lib.caisson.mkLib` is caisson's shadow of caisson-core's `mkLib`.
      It takes the same arguments and calls that `mkLib` with every
      argument that the call gives, `conventions` and `pkgSets` among
      them. Each library argument is handed its library with the names
      under `lib.caisson`. It adds three defaults and one registration:

      - A call that gives a `root` whose `path` is not null and leaves
        `conventions` out gets
        `conventions = lib.caisson.conventions`. A call with no `root`,
        or with a root whose `path` is null, gets no `conventions`.
        `conventions = null` turns the default off.
      - A call with no `conventions` that leaves `pkgSets` out gets the
        package config `default`, as the `pkgSets` input describes.
      - A call that leaves `projects` out lists caisson, the dependency
        named `caisson`, as the `projects` input describes.
      - Where the composition registers packages, the package overlay
        registry holds the overlay that
        [`lib.caisson.nixpkgs.packagesOverlay`](lib.md#lib.caisson.nixpkgs.packagesOverlay)
        assembles from them, as `default`, as the `packages` input
        describes.

      `mkLib` builds a composed library, starting from the empty
      attribute set. It applies these overlays in order:

      1. the caisson-core entries, registered under the
         `caisson-core/<name>` keys, so a registration under one of those
         keys replaces that entry;
      2. the selected registered overlays;
      3. the manifest, which contains the registries.

      In a flake that uses caisson, the selected overlays include the
      `nixpkgs-lib` entry. That entry is the nixpkgs `lib`, loaded from
      the source that `ecosystemSrc "nixpkgs-lib"` resolves. The source
      is what `defaultEcosystemSrc dependencies` returns for the
      `nixpkgs-lib` key, or else the source pinned under exactly that
      name in `dependencies`. The caisson integration overlays import
      the entry. Each source is given as an argument or a declaration.
      The fallback to the exact name in `dependencies` applies to
      ecosystem sources alone (see
      [Ecosystem sources](../concepts/ecosystem-sources.md)).

      The library is built in stages. Each stage is a new fixed point
      over the empty attribute set, with a manifest in
      `lib.caisson.libManifest`. Each stage exists because some `mkLib`
      argument is a function of it:

      - The **core lib** contains the `caisson-core` entries and nothing
        else. The lib overlay registry is added to its manifest.
        `libOverlays`, `libOverlayImports`, and `extraLibOverlayImports`
        receive it.
      - The **bootstrap lib** adds the selected overlays, and with them
        the `nixpkgs-lib` entry and the integration attribute sets.
        `modules`, `configs`, `pkgOverlays`, `evalDataDirs`,
        `sourceDirs`, and `packages` receive it. Its manifest has no
        `modules`, `moduleProjects`, `configs`, `pkgOverlays`,
        `pkgOverlayProjects`, `evalDataDirs`, `evalDataDirProjects`,
        `sourceDirs`, `sourceDirProjects`, or `pkgSets`. The manifest of
        every stage holds `packages`.
      - The **registered lib** is the bootstrap lib with the module
        registrations, the configurations, the package overlay registry,
        and the `evalDataDirs` and `sourceDirs` registries added.
        `pkgSets` receives it, because a package config selects from
        those registries. Its manifest has no `pkgSets`. It is built only
        when a package config is forced.
      - The **full lib** adds `pkgSets`. `mkLib` returns it.

      The core, bootstrap, and registered libs have manifests with
      `childless = true`.

      A registration made with an earlier lib still gets the full lib as
      `closure-lib`. The constructors that the earlier libs contain
      (`mkModule`, the `mkModule` in each integration, `mkLibOverlay`,
      and `mkPkgOverlay`) pass the full lib. The full lib's manifest
      contains the registry, and `closure-lib.caisson.modules.<class>`
      returns its entries, so a module imports another module of the same project by
      name. A registration under a `caisson-core/<name>` key replaces
      that entry from the bootstrap lib on, and the core lib keeps the
      original.

      The manifest records `root` as `lib.caisson.libManifest.root`,
      which `lib.caisson.root` returns. The manifest records
      `dependencies` as `lib.caisson.libManifest.dependencies`. The
      registered overlays and modules get them as
      `closure-lib.caisson.dependencies`, so a registered file has the
      pinned sources under their input names, and no `self`.

      caisson-core's `mkLib` pattern has no `...`, and
      `lib.caisson.mkLib` passes every argument to it. A missing or
      unexpected argument is a Nix error that names `mkLib` and points
      at that pattern. `lib.caisson.mkLib` takes its argument without a
      pattern, so `builtins.functionArgs lib.caisson.mkLib` is `{ }`.

      # Inputs

      Takes an attribute set with these attributes. An argument passed
      as null is treated as left out, except `conventions`, `pkgSets`,
      and `projects`. Their defaults apply only to a call that leaves
      them out.

      `dependencies` (AttrSet; _required_)

      : The project's pinned source trees, as a pin reader returns
        them, such as
        `dependencies = caisson.lib.caisson.pins.flake inputs;` (see
        [`pins`](lib-caisson.md#lib.caisson.pins.flake)).

      `root` (Null | Root; default `null`)

      : The project's identity and location, as a root reader
        returns it, such as
        `root = caisson.lib.caisson.roots.flake inputs ./.;` (see
        [`roots`](lib.md#roots)). Null for a composition that is not a
        top configuration.

      `conventions` (Null | (Path -> AttrSet); default `lib.caisson.conventions` where `root.path` is not null, else `null`)

      : A function of `root.path` that returns registry arguments by
        name, such as [`lib.caisson.conventions`](#lib.caisson.conventions).
        caisson-core's `mkLib` has no default for `conventions`, and
        `lib.caisson.mkLib` has the default described above. Each of
        `modules`, `configs`, `libOverlays`, `pkgOverlays`,
        `evalDataDirs`, `sourceDirs`, `pkgSets`, and `packages` that the
        call leaves out or passes as null takes the field of the same
        name from
        `conventions root.path`. An argument that the call gives wins. A
        field that the result does not give registers nothing. A field
        that names no registry argument is ignored, so a `conventions`
        written for another version of caisson keeps working.

        `mkLib` refuses `conventions` with no `root`, or with a root
        whose `path` is null, and names the root readers. It refuses a
        `conventions` that is not a function, or that returns something
        other than an attribute set, and names what it found. When the
        registry argument of the same name refuses a field that
        `conventions` returns, the error calls it "the `<name>` field
        that `conventions` returns". So the error names `conventions`
        and the field.

      `name` (Null | String; default `null`)

      : The project name, such as `"my-project"`. It is the namespace
        that the project contributes overlays to in the composed
        library, `lib.my-project`. It also names a configuration
        that no parent declares, such as the top configuration. A composition
        with no `name` and no `configModule` is refused when
        configurations are registered for the integration that its
        top configuration uses. When none are, its top configuration has no config
        module.

        Each project entry's key contains the name. A module in the
        registry is keyed `modules.<class>.<name>@<project>`, and the
        project is what follows the last `@`. An entry from a
        consumed project is named `<project>/<name>`. A name that
        contains `/` names an entry that the project took
        from another project. `mkLib` therefore refuses a `name` that is
        empty or that contains `@` or `/`, with an error that gives each
        reason. It refuses a project that `projects` returns under such
        a name in the same way.

        A name that two projects share makes the keys ambiguous too. The
        module system imports one module under a key and drops the
        others. The project in a key is the name that a listed project
        declares, or the name that `projects` returns it under where it
        declares none. `mkLib` refuses two projects in `projects` with
        the same project in their keys unless they are the same project.
        Two projects are the same project when both have a source and
        the sources are the same. The source is the `root` that the
        project manifest records, or `outPath` where the manifest
        records none. It refuses a project in `projects` with this
        `name` in its keys, whatever its source. A project that declares
        no name is keyed by each name it is listed under, so `mkLib`
        refuses it listed under two names from the same source. The
        error says to pass a `name` to `mkLib` in that project, or to
        list it once. The error names the projects and the names they
        are listed under. The refusal fails every output of the top
        configuration. A project that a listed project lists is not checked. It is
        a dependency of that project, and a project with the same name
        and another revision is the same project.

      `modules` (Null | (Lib -> AttrsOf (AttrsOf Module)); default `null`)

      : Receives the bootstrap lib and returns the class-keyed
        registration, built with the integrations' `mkModule` helpers
        (`lib.caisson.nixos.mkModule`, `lib.caisson.flake-parts.mkModule`,
        and so on). `lib.caisson.mkModule "<class>"` is for a class no
        integration covers. `lib: lib.caisson.mkModules ./modules`
        registers the modules of the conventional layout.

      `configs` (Null | (Lib -> AttrsOf (AttrsOf Module)); default `null`)

      : Receives the bootstrap lib and returns the configurations, keyed
        by integration and then name. On disk the layout is
        `configs/<integration>/<name>`, such as
        `configs/nixos-minimal/<name>` for a nixos-minimal NixOS
        configuration. `lib: lib.caisson.mkModules ./configs` registers
        the configurations of that layout. Each configuration takes its
        integration class as its `_class`. The configurations are
        recorded in the manifest, and
        `lib.caisson.configs.<integration>.<name>` returns them.
        A top configuration refers to them by name, and so does a
        configuration that evaluates a child configuration, such as the
        NixOS configuration `laptop` that uses
        `lib.caisson.configs.home-manager.alice` for its child
        `alice`. They need no path out of their directory.

        A group that names no integration, such as `configs/flake`, is
        listed with its entries. Forcing an entry throws an error that
        names the group. Where the group is the class of an integration,
        the error names the directory to move it to, such as
        `configs/flake-parts`. A configuration found by name in such a
        group fails with that error, and the `registries` check lists
        each such entry.

      `libOverlays` (Null | (Lib -> AttrsOf LibOverlay); default `null`)

      : Receives the core lib and returns the registered overlays. An
        entry is made with `lib.caisson.mkLibOverlay`, which applies the
        project closure to it.
        `lib: lib.caisson.mkLibOverlays ./lib-overlays` registers the
        overlays of the layout.

      `libOverlayImports` (Null | (Lib -> [LibOverlay]); default `null`)

      : Selects which registered overlays apply to the flake `lib`. It
        receives the core lib and returns entries from the `libOverlays`
        registry.
        `libOverlayImports = lib: [ lib.caisson.libOverlays.my-overlay ];`
        selects the entry registered as `my-overlay`. When it is null,
        the selection is the entries named `default`, first those of the
        projects listed in `projects` and then the local entry. A
        selection given here replaces that. The entries named `core`
        apply whatever the selection returns. caisson's `core` imports
        the framework names under `lib.caisson`, the nixpkgs library
        from `nixpkgs-lib`, and the integrations, so these are in every
        library. caisson's `default` imports the tooling. The tooling is
        the helpers under `lib.caisson` that need a package set when
        used and that no integration calls: `eval-weight`,
        `mkMemoizedDerivationRead`, and `mkVolatileCheck`.

      `extraLibOverlayImports` (Null | (Lib -> [LibOverlay]); default `null`)

      : Has the same form and adds to the selection, whichever it is. A
        flake that adds an entry with it keeps the default
        selection. A registered overlay can also be exported, so what is
        registered and what is selected can differ.

      `pkgOverlays` (Null | (Lib -> AttrsOf PkgOverlay); default `null`)

      : Receives the bootstrap lib and returns the registered package
        overlays. An entry is made with `lib.caisson.mkPkgOverlay`.
        `lib: lib.caisson.mkPkgOverlays ./pkg-overlays` registers the
        package overlays of the layout (see [Package overlay entries](lib.md#package-overlay-entries)).

      `evalDataDirs` (Null | (Lib -> AttrsOf (AttrsOf Path)); default `null`)

      : Receives the bootstrap lib and returns directories that
        evaluation reads, keyed by kind and then name. An entry is made
        with `lib.caisson.mkEvalDataDir`.
        `lib: lib.caisson.mkEvalDataDirs ./eval-data-dirs` registers the
        directories of the layout (see
        [`evalDataDirs`, `sourceDirs`](lib.md#evaldatadirs-sourcedirs)).

      `sourceDirs` (Null | (Lib -> AttrsOf (AttrsOf (Path | String))); default `null`)

      : Receives the bootstrap lib and returns directories that end up
        in the store, keyed by kind and then name, each a path or a
        string with store-path context. An entry is made with
        `lib.caisson.mkSourceDir`.
        `lib: lib.caisson.mkSourceDirs ./source-dirs` registers the
        directories of the layout.

      `packages` (Null | (Lib -> [Package]); default `null`)

      : Receives the bootstrap lib and returns the project's package
        entries. `lib: lib.caisson.mkPackages ./packages` registers the
        packages of the layout, one directory per package, named after
        its attribute path, that holds its `package.nix`.
        `lib.caisson.mkShardedPackages` lists a directory sharded as
        nixpkgs' `pkgs/by-name` is. A package file takes the closure
        `{ closure-lib, mkPackage, ... }` and returns the function that
        `callPackage` calls. Packages outside such a directory are
        registered through `lib.caisson.mkRawPackages`, which takes
        the functions that `callPackage` calls, keyed by attribute
        path.

        Where the entries are not empty, `lib.caisson.mkLib` registers
        the overlay that
        [`lib.caisson.nixpkgs.packagesOverlay`](lib.md#lib.caisson.nixpkgs.packagesOverlay)
        assembles from them as the package overlay `default`. An entry
        `default` that `pkgOverlays` returns wins over it. The overlay
        places each package under `pkgs.<name>`, where `<name>` is the
        `name` given to `mkLib`. The flake-parts integration publishes
        the derivations that `pkgs.<name>` holds in the set the flake
        runs on as the flat `packages` output, keyed by attribute path.

      `pkgSets` (Null | (Lib -> AttrsOf Configuration); default the package config `default` where no `conventions` applies, given or default, else `null`)

      : Receives the registered lib and returns the package configs by
        name. Each entry is expected to be a configuration of the
        nixpkgs integration, such as one that
        `lib.caisson.nixpkgs.mkConfiguration` returns. `mkLib` registers
        the entries without checking their integration. A call that
        leaves `pkgSets` out, or passes it as null, takes `pkgSets` from
        `conventions`. Through either `mkLib`, a call with a
        `conventions` that gives no `pkgSets` has no package configs
        where it leaves `pkgSets` out or passes it as null.

        `pkgSets = lib: lib.caisson.nixpkgs.mkConfigurations { };`
        declares a package config for each configuration in
        `configs/nixpkgs` (see
        [`caisson.nixpkgs`](lib.md#caissonnixpkgs-module-class-nixpkgsconfig)).
        `lib.caisson.conventions` gives that function, with the package
        config `default` where it declares none. `mkLib` finalizes each
        package config. A package config is named by its attribute name
        in `pkgSets`, such as `stable` for `pkgSets.stable`. Its parent
        is the registered manifest. `mkLib` records the package configs
        in the manifest under `pkgSets`, and the flake takes its package
        sets from there.

        When the call leaves `pkgSets` out and has no `conventions`,
        `lib.caisson.mkLib` declares
        `default = lib.caisson.nixpkgs.mkConfiguration { };`. It does so
        when the library composes the nixpkgs integration, a source
        resolves under the `nixpkgs` key, and the call declares
        `systems`. A call that gives `pkgSets` gets the package configs
        it returns, so `pkgSets = lib: { };` declares none. A call that
        passes `pkgSets = null` and has no `conventions` declares none
        either.

      `defaultEcosystemSrc` (Null | (AttrSet -> AttrSet); default `null`)

      : A function that takes `dependencies` and returns the default
        source for each ecosystem key. The keys are the exact names that
        the integrations resolve.
        `dependencies: { nixos = dependencies.nixpkgs; }` gives the NixOS
        module collection from a checkout pinned under the `nixpkgs`
        key. A flake that takes the library from the same checkout
        declares the input `inputs.nixpkgs-lib.follows = "nixpkgs";`.
        `pins.flake` gives it as the dependency `nixpkgs-lib`, so the
        `nixpkgs-lib` key needs no entry here. An attribute set given in
        place of the function is refused. `mkLib` records what the
        function selects in the manifest as `defaultEcosystemSrc`. It
        records the name of each selected source in `dependencies` as
        `defaultEcosystemSrcNames`, or null for a value that the function
        builds in another way. The `nixpkgs-lib` entry takes its source
        through `ecosystemSrc "nixpkgs-lib"`, as each ecosystem does. The
        integrations interpret the other keys.

      `upgrades` (Null | AttrsOf { updater :: String; args? :: AttrsOf (String | Int | Float | Bool); }; default `null`)

      : The default updater for a dependency, with the arguments to pass
        it. The updater is the program on the workstation that
        `topside dependency upgrade` runs to move the dependency to a
        newer revision. `upgrades` is plain data, an attribute set by
        dependency name:
        `upgrades.colmena = { updater = "tag"; args.pattern = "^v[0-9.]+$"; };`.
        An entry leaves `args` out where the updater takes none. `mkLib`
        records each entry on its dependency in the manifest, as
        `dependencies.<name>.upgrade` (see [`manifest`](lib.md#manifest)).
        A dependency that has a `pin` and that `upgrades` does not name
        is moved by its pin system's updater, such as
        `nix flake update <name>` or `npins update <name>`. The updater
        name is a string and not a registry key, because the updater is
        a program installed on the workstation and not part of the
        composition.

        `mkLib` refuses these entries:

        - an entry that names a dependency that `dependencies` does not
          contain, with a message that lists the dependencies it
          contains;
        - an entry with fields other than `updater` and `args`;
        - an updater that is not a non-empty string;
        - an argument that is not a string, a number, or a boolean;
        - an entry for a dependency without a `pin`, which has no pin
          system to move it. A bare path or string has no `pin`. An
          attribute set may have none, such as a flake input passed to
          `mkLib` as it is.
        - an entry for a dependency whose `pin.follows` is set. Such a
          dependency is a flake input declared as a `follows`, such as
          `nixpkgs-lib.follows = "nixpkgs"`. The message names the
          dependency and the input it follows. The dependency has the
          followed input's tree and no lock entry to move. `pins.flake`
          reads `pin.follows` from the lock in `self`, which a flake's
          outputs cannot force while they are computed. So `mkLib` raises
          this refusal where a field of the dependency's `upgrade` is
          forced. The set of names in `upgrade` is fixed.

        A function, a path, a derivation, a list, or a string with a
        store path in it could contain code for the workstation to run, and
        the composition supplies no such code. Only `mkLib` takes
        `upgrades`. A configuration nested in the top configuration, such as a
        NixOS configuration, has no `upgrades`.

      `systems` (Null | [String]; default `null`)

      : The platforms the project builds on, such as
        `[ "x86_64-linux" ]`.

      `projects` (Null | (AttrSet -> AttrSet); default `dependencies: { inherit (dependencies) caisson; }`)

      : A function of `dependencies`, the set that `defaultEcosystemSrc`
        also receives. It returns the upstream projects by name:
        `dependencies: { inherit (dependencies) my-dep; }`.

        A call that leaves `projects` out lists caisson alone, taken from
        `dependencies` under the name `caisson`. Where `dependencies` has
        no `caisson`, forcing the library raises an error that says to
        pass `projects` or to pin caisson under the name `caisson`. A
        `projects` that the call gives replaces the default. A library
        whose projects leave caisson out has no `lib.caisson`, so a call
        that lists another project lists caisson too:
        `dependencies: { inherit (dependencies) caisson my-dep; }`.
        `lib.caisson.mkLib` passes a `projects` that the call gives to
        caisson-core's `mkLib` unchanged. caisson-core's `mkLib` lists no projects where
        `projects` is `null` or left out, so a call that gives
        `projects = null` lists no projects. The default lists the
        dependency itself, which is the project under `pins.flake` and
        `pins.flake-compat`. Under `pins.npins` the dependency is a
        source tree with no manifest, and `mkLib` refuses it as a
        project. So a call that uses `pins.npins` gives `projects`, as
        the list below shows.

        A project
        provides the attribute sets `libOverlays`, `pkgOverlays`,
        `modules` (keyed by class), and `evalDataDirs` and `sourceDirs`
        (keyed by kind). For a flake built with caisson, `mkLib` takes
        them from the flake manifest, `lib.caisson.evalManifest` in the
        `lib` output, under `outputs.exports`. `mkLib` ignores every
        other output of that flake. A value with no manifest is taken as
        an attribute set that contains these attribute sets itself.

        What the function returns for a project depends on the pin
        reader that produced `dependencies`:

        - Under `pins.flake`, a dependency is the flake input as Nix
          resolved it, outputs included. The dependency is the project.
        - Under `pins.flake-compat`, a flake input is the flake as
          flake-compat evaluates it. It has the outputs and manifest that
          `pins.flake` gives, so the selection is the same. A relative
          path input of the flake itself differs in its source
          information, as
          [`pins.flake-compat`](lib-caisson.md#lib.caisson.pins.flake-compat)
          describes. An input with `flake = false` is its source tree.
        - Under `pins.npins`, a dependency is the source tree that npins
          fetched. The tree has no manifest. The project is what the
          `default.nix` at its root evaluates to. For a caisson project,
          that value is the top configuration.

        ```nix
        # pins.flake or pins.flake-compat
        projects = dependencies: { inherit (dependencies) caisson my-dep; };

        # pins.npins
        projects = dependencies: {
          caisson = import dependencies.caisson;
          my-dep = import dependencies.my-dep;
        };
        ```

        The overlays and package overlays from a project are added to
        their registries, and its modules to the module registry, as
        `<project>/<name>`. Each entry is still selected separately:
        `libOverlayImports` decides which overlays apply, what a
        configuration selects decides which modules it imports, and a
        local registration beats a project entry of the same name. To
        pick a single overlay from a project, or to rename it, register
        it by hand.

      `modules`, `configs`, `libOverlays`, `pkgOverlays`, `evalDataDirs`,
      and `sourceDirs` take exactly the function shape shown, and any
      other value is an error. When caisson-core forces `evalDataDirs` or
      `sourceDirs`, it checks every entry, local or from a listed
      project. Each must be a path or a string with store-path context,
      as `mkEvalDataDir` and `mkSourceDir` return. A local kind that is
      not an attribute set is refused with an error that names the
      registry, the kind, and what was found. An entry of another shape
      is refused with an error that names the registry, the
      `<kind>.<name>` key, and what was found. `libOverlays` and
      `pkgOverlays` return an attribute set of entries by name, each an
      attribute set with `overlay`, as `mkLibOverlay` and `mkPkgOverlay`
      return. A return value of another shape is refused when the
      registry is first forced, with an error that names the registry and
      what it returned. Every composition forces the `libOverlays`
      registry, so a `libOverlays` return value of another shape fails
      any use of the library. A class, an integration, or an entry of
      another shape is refused when it is forced, with an error that names
      the registry, the key, and what was found. A `packages` that is not
      a function, a return value that is not a list, and an item that is
      not a package entry are refused when the entries are forced, and
      each error names the argument.

      # Type

      ```
      mkLib ::
        {
          dependencies :: AttrSet;
          root? :: Null | Root;
          conventions? :: Null | (Path -> AttrSet);
          name? :: Null | String;
          modules? :: Null | (Lib -> AttrsOf (AttrsOf Module));
          configs? :: Null | (Lib -> AttrsOf (AttrsOf Module));
          libOverlays? :: Null | (Lib -> AttrsOf LibOverlay);
          libOverlayImports? :: Null | (Lib -> [LibOverlay]);
          extraLibOverlayImports? :: Null | (Lib -> [LibOverlay]);
          pkgOverlays? :: Null | (Lib -> AttrsOf PkgOverlay);
          evalDataDirs? :: Null | (Lib -> AttrsOf (AttrsOf Path));
          sourceDirs? :: Null | (Lib -> AttrsOf (AttrsOf (Path | String)));
          pkgSets? :: Null | (Lib -> AttrsOf Configuration);
          packages? :: Null | (Lib -> [Package]);
          defaultEcosystemSrc? :: Null | (AttrSet -> AttrSet);
          upgrades? ::
            Null
            | AttrsOf {
              updater :: String;
              args? :: AttrsOf (String | Int | Float | Bool);
            };
          systems? :: Null | [String];
          projects? :: Null | (AttrSet -> AttrSet);
        }
        -> Lib
      ```

      # Examples

      ```nix
      # flake.nix outputs
      lib = caisson.lib.caisson.mkLib {
        dependencies = caisson.lib.caisson.pins.flake inputs;
        root = caisson.lib.caisson.roots.flake inputs ./.;
        name = "my-flake";
        systems = [ "x86_64-linux" ];
      };

      # default.nix, with npins
      lib = caisson.lib.caisson.mkLib {
        dependencies = caisson.lib.caisson.pins.npins ./npins;
        root = caisson.lib.caisson.roots.git ./.;
        projects = dependencies: { caisson = import dependencies.caisson; };
      };
      ```
    */
    mkLib = mkLibIn lib;

    /**
      Gives `mkLib` the registry arguments for the layout that
      [Repository layout](../layout.md) describes. A project with that
      layout need not pass those arguments by hand.

      `conventions path` returns the `mkLib` arguments that the layout
      settles for the tree under `path`. Each value is the function that
      a `mkLib` call would otherwise pass by hand:

      | Name | Value |
      | --- | --- |
      | `modules` | `lib: lib.caisson.mkModules (path + "/modules")` |
      | `configs` | `lib: lib.caisson.mkModules (path + "/configs")` |
      | `libOverlays` | `lib: lib.caisson.mkLibOverlays (path + "/lib-overlays")` |
      | `pkgOverlays` | `lib: lib.caisson.mkPkgOverlays (path + "/pkg-overlays")` |
      | `evalDataDirs` | `lib: lib.caisson.mkEvalDataDirs (path + "/eval-data-dirs")` |
      | `sourceDirs` | `lib: lib.caisson.mkSourceDirs (path + "/source-dirs")` |
      | `packages` | `lib: lib.caisson.mkPackages (path + "/packages")` |
      | `pkgSets` | `lib: lib.caisson.nixpkgs.mkConfigurations { }`, or `default` |

      `pkgSets` declares a package config for each configuration
      registered in `configs/nixpkgs`. Where that directory registers
      nothing, it declares the package config `default`,
      `lib.caisson.nixpkgs.mkConfiguration { }`, through
      `default-pkg-sets.nix`. It does so where the library composes the
      nixpkgs integration, a source resolves under the `nixpkgs` key, and
      the `mkLib` call declares `systems`. Otherwise it returns the empty
      set. It gives the same package configs through `lib.caisson.mkLib`
      and through caisson-core's `mkLib`.

      `packages` lists `packages/`, one directory per package, named
      after its attribute path, that holds its `package.nix`. A project
      that shards the directory replaces the field with
      `lib: lib.caisson.mkShardedPackages (path + "/packages")`.

      `mkLib` applies `conventions` to `root.path`, so a call that passes
      `conventions` also passes a `root`. `lib.caisson.conventions` is
      the default `conventions` of
      [`lib.caisson.mkLib`](#lib.caisson.mkLib). A call that gives a root
      whose `path` is not null and leaves `conventions` out gets
      `lib.caisson.conventions`. The root can be any directory, whatever
      pins it: a flake, a `default.nix` that uses `pins.npins`, or a plain
      path.

      The arguments that the layout does not settle stay in the `mkLib`
      call: `dependencies` from a pin reader, `root` from a root reader,
      and `name`, `systems`, `defaultEcosystemSrc`, `upgrades`, and the
      selections. `projects` selects the dependencies that are caisson
      projects, which only evaluating each dependency would show.

      `conventions = null` turns the default off. The call then registers
      only what its registry arguments give. A call that also leaves
      `pkgSets` out gets the package config `default`. A project can contain a
      directory that is unrelated to caisson but has a registry's name,
      such as another tool's `modules` directory. That project can turn
      the default off or give that registry argument itself.
      caisson-core's `mkLib` has no default, so a call to it passes
      `conventions` to fill the registries from the layout.

      Each function takes its reader from the lib `mkLib` hands it, as
      the hand-written form does. Every name is present whatever the root
      contains. A name whose directory does not exist registers nothing. A
      registry argument that the call gives replaces the value from
      `conventions`. To register more in one registry, give that
      argument. It can take the root from the library it receives, as
      `lib.caisson.root.path`, as the second example shows.
      `lib.caisson.root` is in every library that a `mkLib` argument
      receives, the core lib that `libOverlays` receives as well as the
      bootstrap lib that `modules` receives.

      # Inputs

      `path`

      : The root of the tree, a path value.

      # Type

      ```
      conventions ::
        Path
        -> {
          modules :: Lib -> AttrsOf (AttrsOf Module);
          configs :: Lib -> AttrsOf (AttrsOf Module);
          libOverlays :: Lib -> AttrsOf LibOverlay;
          pkgOverlays :: Lib -> AttrsOf PkgOverlay;
          evalDataDirs :: Lib -> AttrsOf (AttrsOf Path);
          sourceDirs :: Lib -> AttrsOf (AttrsOf (Path | String));
          packages :: Lib -> [Package];
          pkgSets :: Lib -> AttrsOf Configuration;
        }
      ```

      # Examples

      ```nix
      # takes lib.caisson.conventions, as root has a path
      lib = caisson.lib.caisson.mkLib {
        dependencies = caisson.lib.caisson.pins.flake inputs;
        root = caisson.lib.caisson.roots.flake inputs ./.;
        name = "my-flake";
      };

      # one registry extended
      lib = caisson.lib.caisson.mkLib {
        # …
        root = caisson.lib.caisson.roots.flake inputs ./.;
        libOverlays =
          lib:
          lib.caisson.mkLibOverlays (lib.caisson.root.path + "/lib-overlays")
          // {
            extra = lib.caisson.mkLibOverlay ./some/path;
          };
      };
      ```
    */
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

  # The module registry in the form a selection takes modules from: each module wrapped
  # in two modules, one inside the other, the inner one importing the
  # module.
  #
  # The outer module is keyed `modules.<class>.<name>@<project>`: the
  # name of the entry in the registry that holds it and the project that
  # registered it. A registry names an entry of a listed project
  # `<project>/<name>`, and the registry of that project names the
  # same entry `<name>`. The outer key tells which registry entry a
  # module of a configuration is, as the registry it was taken from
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
  # registry a configuration takes the entry from. The entries of
  # caisson are an example: caisson registers `default`, a flake that
  # lists caisson has it as `caisson/default`, and an integration
  # takes it as `default` from the library of caisson. A flake that
  # lists a flake that exports `caisson/default` has the same entry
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
      # holds the entry, and `listedAs` is the name the library lists
      # that project under in `projects`, null for the library itself.
      # The manifest records, by class and name, the project an
      # entry came from (`moduleProjects`), null for an entry it
      # registers itself, and the projects it lists (`projects`). An
      # entry from a project `<project>/<name>` is the entry `<name>` of
      # that project, and the project it re-exports from is found the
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
          # with the project of the entry as this library names it
          # (`originOf`), so the entries of two such projects stay apart.
          # `mkLib` refuses a listed project that declares no name,
          # listed under a name that another listed project declares or
          # that names the composition, as it refuses two projects that
          # declare one name. An error that importing the entry raises
          # names the entry and the project that registered it.
          inner = builtins.addErrorContext "while importing the module `${name}` of the class `${class}`${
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

  # The configuration registry in the form an integration uses. The registry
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
  # forcing `lib.caisson.configs` here would force the value being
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
  # no integration of the library refused when it is forced. The registry
  # is keyed by integration, and no configuration uses a group that
  # names none, so its configurations would drop out of the registry
  # unseen: a flake that still keeps `configs/flake/<name>` after the
  # registry moved to integration names would evaluate with no
  # flake-parts configuration. The group and its entries are listed, so
  # what forces none of them evaluates, and the check `registries`, which
  # forces every entry, fails. A configuration found by name in such a
  # group raises the error of its entry (`configModuleOf`). The error
  # names the group and, when the group is the class of integrations of
  # the library, the directories those integrations take configurations from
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

  # A registry, taken from the manifest of the library. A registry is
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
  present = lib: lib // { caisson = mirrorOf lib // namesIn lib // (lib.caisson or { }); };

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
    "packages"
  ];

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

  # The package overlay entry the packages of a composition make: the
  # overlay `lib.caisson.nixpkgs.packagesOverlay` assembles from the
  # package entries of the manifest, registered as `default`. A
  # composition without packages gets none. The entries come from the
  # manifest of the library the registry argument receives, and the
  # overlay from the library the entry closes over, the full lib.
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

  # `lib.caisson.mkLib`, caisson's shadow of caisson-core's `mkLib`:
  # it calls that `mkLib` with the call's arguments, each library
  # argument handed the names under `lib.caisson`. A call that leaves
  # `conventions` out gets `lib.caisson.conventions` where a root has
  # a path. A call with no `conventions` that leaves `pkgSets` out gets
  # the package config `default` that default-pkg-sets.nix gives. A
  # call that leaves `projects` out gets `defaultProjects`, and a call
  # that gives `projects` passes its value as given, null as well. The
  # `pkgOverlays` of the call, or of `conventions` where the call
  # leaves it out, holds the entry of the packages under `default`.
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
          # root whose path is null, has no directory to register files from, and gets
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
          # and its `pkgOverlays`, or no `pkgOverlays` where it gives
          # none, holds the entry of the packages. A result that is not
          # an attribute set is passed as given, for caisson-core to
          # refuse.
          conventions =
            path:
            let
              result = given path;
              withNames = presentedArguments result;
            in
            if builtins.isAttrs result then
              withNames
              // {
                pkgOverlays = impliedPkgOverlays (
                  if (withNames.pkgOverlays or null) == null then _: { } else withNames.pkgOverlays
                );
              }
            else
              result;
          withConventions = builtins.isFunction given;
        in
        presented
        // (if withConventions then { inherit conventions; } else { })
        // (if args ? pkgSets || withConventions then { } else { pkgSets = defaultPkgSets; })
        // (if args ? projects then { } else { projects = defaultProjects; })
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
        mirrorOf final
        // prevNs
        // namesIn final
        // {
          # The readers merge over what an earlier overlay put under
          # their names, so an overlay can add a reader.
          pins = (prevNs.pins or { }) // pins;
          roots = (prevNs.roots or { }) // roots;
        };
    };
}
