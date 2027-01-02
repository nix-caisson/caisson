# SPDX-License-Identifier: MIT
{
  description = "Literate example flake demonstrating caisson framework usage";

  inputs = {
    /*
      This example lives inside the caisson repository, so its inputs use
      patterns that differ from what an independent downstream flake would do:

      **Floating reference (`path:`):**  `caisson` points at the repository
      root via a relative path.  Nix resolves this against the local source
      tree, so standalone evaluation (`nix flake check` in this directory)
      always tests the current working copy -- no push/lock cycle required.
      The checks partition achieves the same effect by passing `caisson = self;`
      when it fabricates inputs.

      **Shared dependency pinning (`deps` / `follows`):**  Common dependencies
      (nixpkgs, flake-parts) are declared in
      `eval-data-dirs/flake-pins/dev-dependencies/flake.nix` and inherited
      here via `follows`.  This keeps every test and example flake on the
      same versions without maintaining separate lockfiles.

      A standalone consumer flake would instead declare all inputs directly:

          caisson.url = "github:nix-caisson/caisson";
          nixpkgs.url  = "github:NixOS/nixpkgs/nixos-unstable";
          flake-parts.url = "github:hercules-ci/flake-parts";
          nixpkgs-lib.follows = "nixpkgs";
    */
    deps.url = "path:../../eval-data-dirs/flake-pins/dev-dependencies";

    caisson.url = "path:../..";

    nixpkgs.follows = "deps/nixpkgs";
    flake-parts.follows = "deps/flake-parts";

    # caisson takes the library the composition runs on from the input
    # named nixpkgs-lib. This input follows the nixpkgs input, so the
    # library is the `lib` of the same nixpkgs checkout.
    nixpkgs-lib.follows = "nixpkgs";
  };

  outputs =
    inputs@{
      nixpkgs,
      flake-parts,
      caisson,
      ...
    }:
    let
      /*
        Step 1: Bootstrap a composed library.

        `caisson.mkLib` composes a library from registered overlays. The
        names a flake writes (`mkLib`, `mkModules`, the registries, the
        manifest) are under `lib.caisson`, beside the integrations. Your
        overlays contribute your extensions (here, `lib.literate-flake`).

        - `dependencies` are the pinned source trees the composition is built
          from. A module or overlay gets them through `closure-lib`, as
          `closure-lib.caisson.dependencies.<name>`, without threading
          them through every call site.
        - `projects` registers whole upstream contributions: a consumed
          project's exported overlays and modules become available under
          `<project>/<name>`, and the usual selections pick from them per
          item. Registering caisson this way brings in its integrations
          (`lib.caisson`, the flake-parts integration included) and its
          exported modules. `caisson.mkLib` lists caisson, the input
          named `caisson`, where the call leaves `projects` out, as this
          call does. A `projects` that a call gives replaces that
          default, so such a call lists caisson in it too.
        - `modules` receives the bootstrap library, which holds the
          selected overlays and the integrations, and returns the
          class-keyed registration. `mkModules` derives it from the
          conventional layout, `modules/<class>/<name>/default.nix`:
          each entry directory becomes `modules.<class>.<name>`, built
          with `caisson.mkModule <class>`. Everything passed to
          mkModule takes the closure attrset ({ closure-lib,
          mkModule, ... }) as its first argument. A file that does not
          need it takes `{ ... }:`.
        - `configs` is the same registration for `configs/<integration>/<name>`,
          the configurations a top configuration evaluates, keyed by the
          integration that evaluates them rather than by class.
        - `libOverlays` receives the core library, which holds
          caisson-core, with the names under `lib.caisson` that
          `caisson.mkLib` adds. It returns the registered library
          overlays, each an entry such as `lib.caisson.mkLibOverlay`
          makes. `mkLibOverlays` derives them from
          `lib-overlays/<name>/default.nix`. Registering by hand can
          cherry-pick or rename an overlay from elsewhere.
        - `root` is the identity of the flake and where it is:
          `roots.flake inputs ./.` takes the location from `./.` and
          the revision from `inputs.self`.
        - With a `root`, `mkLib` gives these functions for the
          arguments the call leaves out, each reading the directory of
          its name under the root's path, with `pkgOverlays` for
          `pkg-overlays/<name>` and `pkgSets`, a package config for
          each configuration in `configs/nixpkgs/<name>`. A directory
          that does not exist registers nothing. Those functions are
          `caisson.lib.caisson.conventions`, the default of the
          `conventions` argument, and `conventions = null` turns them
          off.
      */
      lib = caisson.lib.caisson.mkLib {
        # The flake pin reader: the inputs as the pinned dependencies of
        # the composition.
        dependencies = caisson.lib.caisson.pins.flake inputs;
        root = caisson.lib.caisson.roots.flake inputs ./.;

        # The project's name, which this flake holds and which is the
        # namespace it contributes to the composed library: the `lib`
        # flake output holds `lib.literate-flake` because of this
        # declaration, and the package scope would land at
        # `pkgs.literate-flake`.
        name = "literate-flake";
      };
    in
    /*
      Step 2: Create the flake outputs.

      `lib.caisson.flake-parts.mkTopConfiguration` wraps flake-parts' mkFlake, injecting the framework's core
      module and threading `lib` as a special arg so modules receive
      the fully composed library.

      - The flake's top-level configuration (systems, caisson settings,
        per-system packages, etc.) is the configuration registered under the name
        declared above, `configs/flake-parts/literate-flake`. `configModule`
        names another.
      - `moduleImports` is a function of the lib that returns the
        registered flake-class modules to activate,
        `lib: [ lib.caisson.modules.flake.<name> ]`, like
        `libOverlayImports` for overlays; the consumed project's modules
        select under their prefixed names. When it is
        omitted, every registered entry named `default` applies: this
        flake's `default` and "caisson/default", caisson's default module (the
        nixpkgs integration's module layer). The `core` entries of the
        class apply to every configuration of the class regardless.
    */
    lib.caisson.flake-parts.mkTopConfiguration { };
}
