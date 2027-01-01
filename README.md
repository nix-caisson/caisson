<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="https://nix-caisson.org/assets/brand/wordmark-dark.svg">
    <img alt="caisson" src="https://nix-caisson.org/assets/brand/wordmark.svg" width="480">
  </picture>
</p>

<p align="center"><em>The foundation framework for composable Nix.</em></p>

<p align="center">
  <strong><a href="https://nix-caisson.org/">Website</a></strong> ·
  <strong><a href="https://nix-caisson.org/docs/">Documentation</a></strong> ·
  <a href="https://nix-caisson.org/docs/getting-started.html">Getting started</a> ·
  <a href="https://nix-caisson.org/docs/reference/lib.html">Reference</a>
</p>

<p align="center">
  <a href="https://github.com/nix-caisson/caisson/actions/workflows/drift.yml"><img alt="drift" src="https://github.com/nix-caisson/caisson/actions/workflows/drift.yml/badge.svg?branch=main&event=schedule"></a>
</p>

<p align="center"><sub>The drift badge reports a daily run against the latest upstream versions. The run builds the checks that hold caisson's expectations of its upstreams. It advances every pin in <code>eval-data-dirs/flake-pins/dev-dependencies</code> (nixpkgs, nixpkgs-lib, flake-parts, home-manager, nix-darwin, system-manager, hjem, colmena, disko, terranix, microvm.nix, NixOps4, nixops4-nixos, nix-topology, kubenix, nixidy, nvf, nixvim, nemacs, treefmt-nix, nix-unit, nix-vm-test, and caisson-core) and caisson's flake inputs. Red means an upstream moved and broke an expectation caisson holds.</sub></p>

---

caisson is a Nix library for declaring configurations nested inside one
another and publishing them as outputs. A project's top configuration
is the configuration that its `mkTopConfiguration` call evaluates.
Every configuration other than a package config is nested in the top
configuration. A package config is declared in `mkLib`'s `pkgSets`,
and its parent is the library. The top configuration can declare NixOS,
nix-darwin, home-manager, system-manager, hjem, colmena, disko,
microvm.nix, terranix, nvf, nixvim, and other configurations. Each of
those can declare more configurations. A colmena configuration holds
the NixOS configurations it deploys, and a NixOS configuration can
hold the home-manager configurations for its users. A nested
configuration is evaluated with what its parent gives it: the library
and pins, the systems, the package set, and modules added to its
defaults. A home-manager configuration can use the settings of the
NixOS configuration it is nested in, such as its user's account, and
the NixOS configuration can use settings from it. caisson evaluates a
configuration once without its children and gives that result to the
children, so no child can depend on itself through its parent.
Sibling configurations use each other's settings only where
their parent allows it, as the NixOS configurations in a colmena hive
do.

caisson keeps library functions, modules, and configurations in
separate files and registers each file under the name its path gives.
By convention, library functions live in `lib` under the project name.
Modules are registered under their class, the name of the module
system that evaluates them, such as `nixos` or `homeManager`. A
NixOS module therefore stays out of a home-manager configuration.
Each file registered with a constructor such as `mkModule` gets the
dependencies pinned by the project that defines it, its closed-over
dependencies. A project that imports a module from
another project does not declare that module's dependencies.

A project can be a flake, or a `default.nix` whose dependencies are
pinned with npins or read from a `flake.lock` with flake-compat.
[topside](https://github.com/nix-caisson/topside) is the command-line
tool for a caisson project. For the project in the
[NixOS, home-manager, and colmena](https://nix-caisson.org/docs/guides/nixos-home-manager-colmena.html)
guide, `topside configuration tree` prints the configurations and the
outputs each is published under:

```console
$ topside configuration tree
homelab (flake-parts)   ...
└── colmenaHive (caisson-colmena)                configurations.caisson-colmena.colmenaHive, colmenaHive
    ├── laptop (nixos, x86_64-linux)             configurations.nixos.laptop, nixosConfigurations.laptop
    │   └── alice (home-manager, x86_64-linux)   configurations.home-manager."alice@laptop", homeConfigurations."alice@laptop"
    └── server-1 (nixos, x86_64-linux)           configurations.nixos.server-1, nixosConfigurations.server-1
```

## Quick start

[Getting started](https://nix-caisson.org/docs/getting-started.html)
builds this example, a flake with a library function, a package built
from it, and a check. Getting started explains each file and adds a
development shell. Its section
[Without flakes](https://nix-caisson.org/docs/getting-started.html#without-flakes)
calls the same `mkLib` with dependencies pinned with npins.

```
flake.nix
configs/flake-parts/my-project/default.nix
lib-overlays/default/default.nix
pkg-overlays/default/default.nix
```

`flake.nix`:

```nix
{
  description = "A first project that uses caisson";

  inputs = {
    caisson.url = "github:nix-caisson/caisson";
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
    # caisson takes the library of nixpkgs from the input named
    # nixpkgs-lib. This input follows the nixpkgs input, so the library
    # comes from the same nixpkgs checkout.
    nixpkgs-lib.follows = "nixpkgs";
    flake-parts.url = "github:hercules-ci/flake-parts";
  };

  outputs =
    inputs@{ caisson, ... }:
    let
      lib = caisson.lib.caisson.mkLib {
        # The pinned dependencies of the project, taken from the inputs
        # of the flake.
        dependencies = caisson.lib.caisson.pins.flake inputs;
        # The identity of the project: this directory, with its revision
        # from `inputs.self`. mkLib fills the registries from the
        # directories under it.
        root = caisson.lib.caisson.roots.flake inputs ./.;

        # The name of the project: the namespace its lib overlays
        # contribute to (`lib.my-project`) and the name of the
        # configuration registered in configs/flake-parts/my-project.
        name = "my-project";

        # The systems the configurations are evaluated for.
        systems = [ "x86_64-linux" ];

        # With no `projects`, mkLib lists caisson, the input named
        # `caisson`: its integrations join the library under
        # `lib.caisson`, and its modules join the module registry under
        # `caisson/<name>`.
      };
    in
    lib.caisson.flake-parts.mkTopConfiguration { };
}
```

`configs/flake-parts/my-project/default.nix`, the top configuration:

```nix
{ ... }:
{ lib, ... }:
{
  perSystem =
    { pkgs, ... }:
    {
      packages.default = pkgs.my-project.greet;
      checks.greeting =
        assert lib.my-project.greeting "Nix" == "Hello, Nix!";
        pkgs.my-project.greet;
    };
}
```

`lib-overlays/default/default.nix`:

```nix
{ ... }:
{
  overlay = final: prev: {
    my-project = (prev.my-project or { }) // {
      greeting = name: "Hello, ${name}!";
    };
  };
}
```

`pkg-overlays/default/default.nix`:

```nix
{ closure-lib, ... }:
{
  overlay = final: prev: {
    my-project = (prev.my-project or { }) // {
      greet =
        let
          greeting = closure-lib.my-project.greeting "world";
        in
        final.writeShellScriptBin "greet" ''
          echo ${final.lib.escapeShellArg greeting}
        '';
    };
  };
}
```

`nix build` builds the `greet` script, and `nix flake check` builds the
`greeting` check.

## Integrations

An integration is the attribute set under `lib.caisson`, such as
`lib.caisson.nixos`, whose `mkConfiguration` declares and evaluates
one tool's configurations. Its ecosystem keys are the
dependency names it takes the tool's sources from (see Ecosystem
sources).
[Choosing an integration](https://nix-caisson.org/docs/guides/integrations.html)
lists the module class, output, and checks for each integration.

| Integration | Ecosystem keys | Evaluates |
| --- | --- | --- |
| `flake-parts` | `flake-parts` | flake outputs |
| `structural` | | a configuration that declares other configurations and publishes them, without flake-parts |
| `nixpkgs` | `nixpkgs` | package sets and overlays |
| `nixos` | `nixos` | NixOS configurations |
| `nixos-minimal` | `nixos` | NixOS configurations evaluated without the NixOS base modules |
| `nixos-test` | `nixos` | NixOS VM tests, published as checks |
| `nix-unit` | | unit tests of Nix code, run with nix-unit |
| `nix-darwin` | `nix-darwin`, `nixpkgs` | nix-darwin configurations |
| `system-manager` | `system-manager`, `nixos` | system-manager configurations on other Linux distributions |
| `home-manager` | `home-manager` | home-manager configurations |
| `home-manager-minimal` | `home-manager` | home-manager configurations evaluated with home-manager's minimal module list |
| `hjem` | `hjem` | the files and packages for a user, as hjem manifests |
| `caisson-colmena` | `colmena` | a colmena hive whose nodes are the NixOS configurations nested in it |
| `colmena` | `colmena` | a hive written for colmena, taken as it is |
| `caisson-disko` | `disko` | a disk layout, with the NixOS configurations installed onto it nested in it |
| `disko` | `disko` | a standalone disk layout, in disko's upstream form |
| `caisson-facter` | | the hardware in a machine, as a nixos-facter report, with its NixOS configurations and disk layouts nested in it |
| `caisson-microvm` | `microvm` | microvm.nix guests nested in the NixOS configuration that runs them |
| `microvm` | `microvm`, `nixos` | a microvm.nix guest in microvm.nix's upstream form |
| `caisson-nixops4-composite` | `nixops4`, `nixops4-nixos` | a composite in a NixOps4 root, a component that holds members |
| `caisson-nixops4-resource` | `nixops4`, `nixops4-nixos` | a resource in a NixOps4 root, a component that a provider manages |
| `nixops4` | `nixops4`, `nixops4-nixos` | the root modules for NixOps4, as NixOps4's `mkRoot` takes them |
| `terranix` | `terranix` | Terraform configurations written as terranix modules |
| `treefmt-nix` | `treefmt-nix` | the formatters for a source tree, as treefmt-nix modules |
| `nvf` | `nvf` | a Neovim written as nvf modules |
| `nixvim` | `nixvim` | a Neovim written as nixvim modules |
| `nemacs` | | an Emacs written as nemacs modules |
| `nix-topology` | `nix-topology` | a diagram of the NixOS configurations nested in the nix-topology configuration |
| `kubenix` | `kubenix` | Kubernetes resources written as kubenix modules |
| `nixidy` | `nixidy` | an Argo CD environment written as nixidy modules |

Where a tool has an integration named `caisson-<tool>` and one named
`<tool>`, the `caisson-<tool>` integration nests the tool's
configurations in caisson's tree. The `<tool>` integration takes
configurations written in the tool's upstream form, for porting.

A configuration nested in the top configuration behaves the same way whether
an integration in the table evaluates it or an integration written by
following
[Writing an integration](https://nix-caisson.org/docs/guides/writing-an-integration.html)
does. It takes its module from `configs/<integration>/<name>` when it
is given none, and selects modules from `modules/<class>/<name>`. When
it passes no `moduleImports`, it also gets the modules that
`caisson.forChildren`, `caisson.forNearestChildren`, and
`caisson.forDirectChildren` add to what it selects by default. It
declares checks that the top configuration gathers under `checks.<system>`,
and a misspelled option in it fails only the outputs built from it.

## Ecosystem sources

An integration takes the source for its tool from the first of these
that names one:

1. the `ecosystemSrc` argument to the configuration, a function of the
   dependencies, as in `ecosystemSrc = dependencies: dependencies.nixos-unstable;`
2. the attribute named by the key in what the `defaultEcosystemSrc`
   function passed to `mkLib` returns
3. the dependency named exactly as the key

A flake-parts configuration declared with `dependencies` adds pins for
itself and the configurations nested in it. A name that the
configuration above already pins keeps that pin. The nixpkgs library
comes from the `nixpkgs-lib` key, by the second and third steps.

An integration refuses a source that lacks a file or an attribute it
uses. The message names the configuration, the key, the source, and
what the source lacks. The refusal fails that configuration, its
outputs, and its checks, and the configurations beside it and above it
keep working. A refused `nixpkgs-lib` source fails every output, and a
refused nixpkgs source in a package config fails the package sets built
from it.

caisson pins none of these ecosystems. caisson's flake inputs are
caisson-core, nixpkgs-lib, and flake-parts, and they are used when
caisson itself is evaluated. caisson's `default.nix` reads the same
pins from `flake.lock`.
[Ecosystem sources](https://nix-caisson.org/docs/concepts/ecosystem-sources.html)
describes the keys.

## Modules across classes

The registry groups each class's modules by name. A feature that
configures more than one class is a module of the same name in each
class, such as `modules/nixos/gaming` and `modules/homeManager/gaming`.
A module passes its counterpart in another class to the configurations
nested in its configuration through `caisson.forDirectChildren`,
`caisson.forNearestChildren`, or `caisson.forChildren`.
`modules/nixos/gaming` adds the home-manager module to the default
selection in each home-manager configuration that its NixOS
configuration declares:

```nix
caisson.forDirectChildren.extraDefaultModuleImports.homeManager = _lib: [
  closure-lib.caisson.modules.homeManager.gaming
];
```

The module names its counterpart through `closure-lib`, the library
of the project that registers the module. A project that lists the
registering project has the counterpart under a prefixed name, such
as `"acme/gaming"`, so the home-manager configuration's library does
not have it as `gaming`.

`caisson.forNearestChildren` also passes through configurations of
other classes in between, such as a structural group or a NixOS
configuration nested in it, and gives the module to the nearest
home-manager configurations on each path down.
[Nested configurations](https://nix-caisson.org/docs/concepts/nested-configurations.html#modules-for-nested-configurations)
compares the options.

## Documentation

- [Getting started](https://nix-caisson.org/docs/getting-started.html):
  a first project, with a flake and without one.
- [Concepts](https://nix-caisson.org/docs/concepts/configurations-and-modules.html):
  configurations and modules, nested configurations, closed-over
  dependencies, module classes, library overlays, and ecosystem
  sources.
- [Guides](https://nix-caisson.org/docs/guides/nixos-home-manager-colmena.html):
  worked examples, whose example projects are evaluated in CI against
  caisson's main branch.
- [Reference](https://nix-caisson.org/docs/reference/lib.html):
  the `lib.caisson` functions and the module options.
- [Deep dives](https://nix-caisson.org/docs/deep-dives/how-lib-is-composed.html):
  how `lib` is composed and how dependencies are closed over.
- [`examples/literate-flake/`](examples/literate-flake/): an annotated
  flake with modules, configurations, and lib overlays.

The documentation is maintained in
[nix-caisson/nix-caisson.github.io](https://github.com/nix-caisson/nix-caisson.github.io).
This repository carries the contributor notes under
[`docs/development/`](docs/development/).

## Verification

```
nix flake check
```

builds the checks in `configs/flake-parts/checks`. They include the
nix-unit tests in `tests/unit`, the integration flakes in
`tests/integration`, the pinned-world suite in `tests/pinned-world`,
the VM tests, the `eval-weight` check of evaluation cost against
`tests/eval-weight/baseline.json`, and the nixfmt check. The
integration flakes are consumer flakes that use
caisson and assert that composition behaves as documented. The
pinned-world suite evaluates caisson against the upstreams pinned in
`eval-data-dirs/flake-pins/dev-dependencies/flake.lock`.
[`docs/development/testing.md`](docs/development/testing.md) describes
each suite.

## Binary cache

CI publishes the store paths it builds to a public cache at
`caisson.cachix.org`, signed with the project's key. Using it is
optional, and everything builds from source without it.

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
