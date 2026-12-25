<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="https://nix-caisson.github.io/assets/brand/wordmark-dark.svg">
    <img alt="caisson" src="https://nix-caisson.github.io/assets/brand/wordmark.svg" width="480">
  </picture>
</p>

<p align="center"><em>The foundation framework for composable Nix flakes.</em></p>

<p align="center">
  <strong><a href="https://nix-caisson.github.io/">Website</a></strong> ·
  <strong><a href="https://nix-caisson.github.io/docs/">Documentation</a></strong> ·
  <a href="https://nix-caisson.github.io/docs/getting-started.html">Getting started</a> ·
  <a href="https://nix-caisson.github.io/docs/reference/lib.html">Reference</a>
</p>

<p align="center">
  <a href="https://github.com/nix-caisson/caisson/actions/workflows/drift.yml"><img alt="drift" src="https://github.com/nix-caisson/caisson/actions/workflows/drift.yml/badge.svg?branch=main&event=schedule"></a>
</p>

<p align="center"><sub>The drift badge reports the daily run of the pinned-world suite against the current upstreams (nixpkgs, home-manager, colmena, disko, nix-darwin, hjem, terranix, system-manager); red means an upstream moved and broke an expectation caisson holds.</sub></p>

---

caisson exists to make a flake ecosystem practical to build on.

If you publish a flake, caisson lets you depend on whatever you need
without making that your consumer's problem. What you export has access
to your declared inputs, so a consumer does not have to re-declare your
dependencies or `follows`-pin them to make your modules work. They can
still override a pin when they want to.

If you consume a flake, adopting caisson yourself gives you the machinery
to compose what you pull in: libraries and modules from several flakes
fit together instead of colliding.

## Quick start

Use `lib.caisson.mkLib` to compose your library, then
`lib.caisson.flake-parts.mkTopConfiguration` to produce the flake outputs. By convention, your primary configuration
lives in `configs/flake-parts/<flake-name>`, and the registrations are read
from the directories: `modules/<class>/<name>`, `configs/<integration>/<name>`,
`lib-overlays/<name>` and `pkg-overlays/<name>`. Modules are named by class, because
integrations share classes; configurations are named by integration,
because a configuration for nixos-minimal is not a configuration for
nixos, though both are of the class `nixos`.

The example below is a flake. caisson does not require flakes:
[Getting started](https://nix-caisson.github.io/docs/getting-started.html#without-flakes)
sets up a project whose dependencies are pinned with npins.

```nix
{
  inputs = {
    caisson.url = "github:nix-caisson/caisson";
    # The ecosystems this flake composes with: nixpkgs, and
    # flake-parts for the flake evaluation, found by the names of
    # the inputs.
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
    flake-parts.url = "github:hercules-ci/flake-parts";
    # caisson takes the library of nixpkgs from the input named
    # nixpkgs-lib. This input follows the nixpkgs input, so the
    # library comes from the same nixpkgs checkout.
    nixpkgs-lib.follows = "nixpkgs";
  };

  outputs = inputs@{ self, caisson, ... }:
    let

      # Compose a library. Everything a flake writes is under
      # lib.caisson: the names that compose and register (mkLib,
      # mkModules, the registries, the manifest) and one namespace
      # per integration (lib.caisson.flake-parts, lib.caisson.nixos).
      lib = caisson.lib.caisson.mkLib {
        # The flake pin reader: your inputs as the pinned dependencies
        # of the composition, and the root from `self`.
        inherit (caisson.lib.caisson.pins.flake inputs) dependencies root;

        # The project's name: the name of the configuration below,
        # which no parent declares, and the namespace this flake
        # contributes to the composed library.
        name = "my-flake";

        # The systems the configurations are evaluated for.
        systems = [ "x86_64-linux" ];

        # A flake with NixOS configurations names the nixpkgs input as
        # the source of the NixOS module collection:
        # defaultEcosystemSrc = dependencies: { nixos = dependencies.nixpkgs; };

        # Consume caisson as a project: its integrations and its
        # exported modules join the registries under `caisson/<name>`.
        # A function of the dependencies the pin reader returned; a
        # flake input is the project itself.
        projects = dependencies: { inherit (dependencies) caisson; };

        # The arguments the caisson layout settles, read from the
        # directories of this flake: the class-keyed modules in
        # modules/<class>/<name>/default.nix (closed over your
        # dependencies, importable here, exportable to downstream
        # consumers), the configurations in
        # configs/<integration>/<name>/default.nix, the library overlays
        # in lib-overlays/<name>/default.nix, the package overlays in
        # pkg-overlays/<name>/default.nix, and a package config for each
        # configuration in configs/nixpkgs/<name>. A directory that does
        # not exist registers nothing, and with no configuration in
        # configs/nixpkgs the flake has the package config `default`.
        # The library overlays named `default` compose without a
        # selection (this flake's `default` and `caisson/default`), and
        # the `core` entries compose regardless.
        inherit (caisson.lib.caisson.conventions ./.)
          modules configs libOverlays pkgOverlays pkgSets;

        # To register more, bind `conventions = caisson.lib.caisson.conventions ./.;`
        # in the `let` and append to the function it gives:
        # libOverlays = lib: conventions.libOverlays lib // {
        #   extra = lib.caisson.mkLibOverlay ./some/path;
        # };
        # A flake with another layout writes the registration by hand
        # (`modules = lib: { flake.default = lib.caisson.flake-parts.mkModule ./some/path; }`).

        # The default updater of a dependency, plain data that
        # `topside upgrade` reads from the manifest. A dependency not
        # named here moves by `nix flake update <name>`.
        # upgrades.caisson = { updater = "tag"; args.pattern = "^v[0-9.]+$"; };

      };

    in lib.caisson.flake-parts.mkTopConfiguration {

      # Your primary config is the configuration registered under the name declared
      # above, configs/flake-parts/my-flake. Pass `configModule` to evaluate
      # another.

      # Which registered flake modules apply. Omitted, every entry named
      # `default` applies (this flake's `default` and `caisson/default`);
      # the `core` entries apply regardless.
      # moduleImports = lib: [
      #   lib.caisson.modules.flake.default
      #   lib.caisson.modules.flake."caisson/default"
      # ];

    };
}
```

caisson does not require a flake. A caisson top that is not a flake
reads its dependencies with another pin reader, and `projects` selects
from what that reader returns. `pins.flake-compat ./.` reads the
`flake.lock` beside a `flake.nix` and hands over each flake input
evaluated, as `pins.flake` does, so the selection is the same.
`pins.npins ./npins` hands over each pin as the source tree it fetched,
and the project is the value of the `default.nix` at its root:

```nix
projects = dependencies: { caisson = import dependencies.caisson; };
```

## Integrations

caisson ships integrations that carry its benefits throughout the Nix
ecosystem. Several integrations may read the same source tree: `nixpkgs`
reads the package set of a nixpkgs checkout, under the key `nixpkgs`,
and `nixos` reads its NixOS module collection, under the key `nixos`.
The ecosystem column lists the keys an integration resolves its sources
by.

| Integration | Ecosystem | for |
| --- | --- | --- |
| `flake-parts` | `flake-parts` | flake outputs |
| `nixpkgs` | `nixpkgs` | package sets and overlays |
| `nixos` | `nixos` | NixOS configurations |
| `nix-darwin` | `nix-darwin`, and `nixpkgs` for `nixpkgs.source` | nix-darwin configurations of macOS systems, evaluated with nix-darwin and published as the `darwinConfigurations` that `darwin-rebuild` reads; the home-manager configurations and hjem configurations nested in a nix-darwin configuration are activated by that nix-darwin configuration |
| `nixos-minimal` | `nixos` | the `nixos` class under the minimal evaluator (no NixOS base modules); a second integration over the class `nixos` owns |
| `nixos-test` | `nixos` | NixOS VM tests, the test modules that `pkgs.testers.runNixOSTest` takes, evaluated with `evalTest` of nixpkgs for each system and published in no output: each test is the check `test`, the run of the test driver, of the category `vm`; a test nested in a NixOS configuration gets the settings of that NixOS configuration through its manifest |
| `nix-unit` | none | unit tests of Nix code, run with nix-unit. Each nix-unit configuration names a file of test cases and is evaluated for each system. Its check `unit`, of the category `unit`, runs nix-unit over the file in the build sandbox. The file receives the library of the configuration that declares the nix-unit configuration, which the check composes again in the sandbox from its record. |
| `home-manager` | `home-manager` | Home Manager configurations |
| `home-manager-minimal` | `home-manager` | the `homeManager` class with Home Manager's necessary modules alone, the configuration importing what it uses from `modulesPath`; a second integration over the class `home-manager` owns |
| `hjem` | `hjem` | the files and packages of a user, as hjem manifests; activated by the NixOS, nix-darwin, or system-manager configuration that declares them, or applied with `hjem standalone` |
| `terranix` | `terranix` | Terraform configurations written as terranix modules, published as `terranixConfigurations` of the `config.tf.json` files Terraform reads |
| `caisson-colmena` | `colmena` | colmena configurations whose nodes are the NixOS configurations nested in the colmena configuration, published as the hive colmena's command reads; the colmena integration we recommend for new configurations |
| `colmena` | `colmena` | a hive written for colmena, taken as it is, with each node a NixOS configuration; for porting an existing hive and the modules written for it |
| `caisson-disko` | `disko` | disk layouts; a disk layout declares the NixOS configurations installed onto it as child configurations; such a NixOS configuration gets the layout's file systems and no disko scripts; the disko integration we recommend for new configurations |
| `disko` | `disko` | a standalone disk layout, written as disko reads it and published as the `diskoConfigurations.<name>` that disko's command formats and mounts; a NixOS configuration that carries its layout, as `disko-install` and disko's image builder expect, is a NixOS configuration that selects caisson's `disko` NixOS module |
| `caisson-facter` | none | the hardware of a machine, a nixos-facter report checked against the report versions caisson knows and extended with a project's options; the NixOS configurations and disk layouts of that machine are nested in the caisson-facter configuration; each value in the report file is a default that a module replaces by defining it, and a list is replaced whole; such a NixOS configuration gets the resulting report through nixpkgs' `hardware.facter`, and such a layout gets it as `facter.report`. A NixOS configuration evaluated without a caisson-facter configuration above it reads a report by setting nixpkgs' `hardware.facter.reportPath` |
| `caisson-microvm` | `microvm` | microvm.nix guests nested in the NixOS configuration that runs them; each guest is a NixOS configuration, nested in the caisson-microvm configuration, that sets its `microvm.*` options and gets microvm.nix's guest module by default; the NixOS configuration that runs them selects caisson's `microvm-host` NixOS module, which defines microvm.nix's `microvm.vms.<guest>` from them; the microvm integration we recommend for new configurations |
| `microvm` | `microvm`, and `nixos` for the NixOS module collection of the guest | a microvm.nix guest written as microvm.nix reads it, a NixOS configuration that sets its `microvm.*` options itself; the NixOS configuration that runs the guest declares it under `caisson.nixos.configurations`; a second integration over the class `nixos` owns; its check `runner` builds the runner microvm.nix builds for it; for porting an existing guest |
| `caisson-nixops4-composite` | `nixops4` | a composite of a NixOps4 deployment, evaluated when NixOps4 deploys, with its members, the composites and resources nested in the composite; it declares providers and reads the outputs of its members; the composite declared under the name `nixops4` where no composite holds it is the root, published as the `nixops4` output the NixOps4 command reads; the NixOps4 integration we recommend for new configurations |
| `caisson-nixops4-resource` | `nixops4` | a resource of a NixOps4 deployment, evaluated when NixOps4 deploys, holding the caisson configurations it deploys; a NixOS configuration nested in the resource is deployed over SSH as nixops4-nixos deploys one |
| `nixops4` | `nixops4` | the root modules of a NixOps4 deployment, written as NixOps4 users write them for `mkRoot`, each component evaluated by caisson and each NixOS configuration that nixops4-nixos deploys a caisson NixOS configuration; the configuration named `nixops4` is published as the `nixops4` output; for porting an existing deployment |
| `treefmt-nix` | `treefmt-nix` | the formatters of a source tree, as treefmt-nix modules; the configuration named `formatter` is published as the `formatter.<system>` that `nix fmt` runs |
| `nvf` | `nvf` | a Neovim written as nvf modules, published as `nvfConfigurations.<system>.<name>`, in the shape `neovimConfiguration` returns, kept in a separate Nix profile that the NixOS configuration, home-manager configuration, or hjem configuration that declares the nvf configuration activates; its check `activation` builds the activation package of that profile |
| `nixvim` | `nixvim` | a Neovim written as nixvim modules, published as `nixvimConfigurations.<system>.<name>`, kept in a profile as an nvf configuration is, with the same check `activation` |
| `nemacs` | none | an Emacs written as nemacs modules, whose `core` module the flake of nemacs registers; published as `nemacsConfigurations.<system>.<name>` with its `package`, its `activationPackage` and its `profile`, kept in a profile as an nvf configuration is, with the same check `activation` |
| `nix-topology` | `nix-topology` | the diagram of the NixOS configurations nested in the nix-topology configuration, directly or through a structural group, as nix-topology renders it; those NixOS configurations get the NixOS module of nix-topology by default; the configuration named `topology` is published as `topology.<system>`; its check `output` builds the diagram |
| `kubenix` | `kubenix` | Kubernetes resources written as kubenix modules, published as `kubenixConfigurations.<system>.<name>`, the evaluation result, whose `config.kubernetes.result` is the JSON `kubectl apply -f` reads; its check `result` builds that JSON file |
| `nixidy` | `nixidy` | an Argo CD environment written as nixidy modules, evaluated with nixidy's `mkEnv` and published as the `nixidyEnvs.<system>.<name>` the nixidy CLI reads; its check `environment` builds the rendered manifests |
| `system-manager` | `system-manager`, and `nixos` for its NixOS modules | the systems of machines running another Linux distribution, published as the `systemConfigs` that `system-manager switch` reads; the home-manager configurations, hjem configurations, and profiles of the nvf and nixvim configurations nested in a system-manager configuration are activated by that system-manager configuration |
| `structural` | none | a configuration that publishes the child configurations it declares and does nothing else: the caisson top of a repository whose point is what it exports, such as caisson itself, or a group of configurations nested in another configuration |

Each integration finds its ecosystem in this order: the `ecosystemSrc`
argument, then `defaultEcosystemSrc.<name>` in your `mkLib` call, then
the entry named exactly `<name>` in the `dependencies` you passed to `mkLib`.
A flake-parts configuration declared with `dependencies` adds to those
for itself and the configurations declared inside it, so `ecosystemSrc`
can select an added dependency there, and an ecosystem that neither
`defaultEcosystemSrc` nor the `dependencies` of `mkLib` names resolves
to the added dependency of that name.
Each integration refuses a source that lacks a file or an attribute it
reads, with a message that names the configuration, the key, the
source, and what the source lacks. The refusal fails that
configuration, its outputs, and its checks, and leaves the
configurations beside it and above it working.
caisson pins none of these ecosystems. caisson's flake inputs are
caisson-core, nixpkgs-lib and flake-parts, used when caisson itself is
evaluated.

## Aspects

The lib overlay `denish` gives `lib.caisson.denish.mkAspect`, which
writes an aspect in the manner of [den](https://github.com/denful/den):
a module of the class generic whose parts are modules registered in
their classes. Selected in a NixOS, nix-darwin or system-manager
configuration, it imports its part for that class and adds its
home-manager and hjem parts to the defaults of the home-manager and
hjem configurations nested in that configuration. caisson's `default` entry does not
import it, so a composition names it in a selection:

```nix
extraLibOverlayImports = lib: [ lib.caisson-core.libManifest.libOverlays."caisson/denish" ];
```

[`docs/development/denish.md`](docs/development/denish.md) shows an
aspect and maps the features of den onto caisson.

## Going deeper

- [Concepts](https://nix-caisson.github.io/docs/concepts/closed-over-dependencies.html):
  closed-over dependencies, module classes, library overlays, and ecosystem sources,
  each explained with the reasoning behind the design.
- [Reference](https://nix-caisson.github.io/docs/reference/lib.html):
  the `lib.caisson` API and module options.
- [Deep dives](https://nix-caisson.github.io/docs/deep-dives/how-lib-is-composed.html):
  how `lib` is composed and how dependencies are closed over.
- [`examples/literate-flake/`](examples/literate-flake/): a working,
  annotated flake demonstrating the whole structure end to end.

The documentation is maintained in
[nix-caisson/nix-caisson.github.io](https://github.com/nix-caisson/nix-caisson.github.io)
and published as [the caisson docs](https://nix-caisson.github.io/docs/);
this repository carries only the contributor notes under
[`docs/development/`](docs/development/).

## Verification

```
nix flake check
```

runs the unit tests and integration flakes (consumer flakes that import
this project and assert that composition behaves as documented).

## Binary cache

CI publishes the store paths it builds to a public cache at
`caisson.cachix.org`, signed with the project's key. Using it is
optional; everything builds from source without it.

```
cachix use caisson
```

or, directly in Nix configuration:

```
extra-substituters = https://caisson.cachix.org
extra-trusted-public-keys = caisson.cachix.org-1:iAqoNapIW5L9DR+bKG9JjAsGkfn7J2jez3sFgqFxwl0=
```

## Trademarks

Despite the org name, caisson is an independent project and is not
affiliated with, endorsed by, or sponsored by the NixOS Foundation.
Nix and NixOS are trademarks of the NixOS Foundation.
