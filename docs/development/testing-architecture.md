# Testing Architecture

This document explains how caisson's tests are wired into the flake's check
infrastructure. The setup is non-obvious: test flakes live as independent
`flake.nix` files in the source tree but are not evaluated by the Nix flake
machinery. Instead, the checks configuration evaluates each test flake from
source with `lib.caisson.callConsumerFlake`, which wires inputs explicitly.
The checks configuration is the flake-parts configuration in
`configs/flake-parts/checks`. It is nested in `configs/flake-parts/caisson`,
the flake-parts configuration that caisson's flake evaluates.

> **Nix version note (2.31.3, March 2026):** The evaluate-from-source pattern
> exists because the Nix flake machinery cannot natively evaluate nested flakes
> within a parent flake's evaluation, and `builtins.getFlake` cannot handle paths
> in pure mode. If future Nix versions add first-class support for nested flake
> evaluation or lift the pure-mode path restriction, this wiring could be
> replaced with direct flake calls.

For commands and test conventions, see [testing.md](./testing.md).

## Overview

All checks are declared in the **checks configuration**
(`configs/flake-parts/checks`), a flake-parts configuration that the top configuration in
`configs/flake-parts/caisson` declares under
`caisson.children.flake-parts.checks`. The checks configuration:

1. Adds the development-time dependencies of
   `eval-data-dirs/flake-pins/dev-dependencies` to the dependencies of the
   top configuration, read by the flake-compat pin reader,
   `lib.caisson.pins.flake-compat`
2. Evaluates each test and example flake from source with
   `callConsumerFlake`, resolving the flake's declared inputs from a shared
   pool
3. Defines the resulting `checks.<system>` attrsets, plus a few inline checks
   and the `eval-weight` check, as its `checks` under `perSystem`

The top configuration gathers the checks of the checks configuration into its
`checks` output, so `nix flake check` runs everything the checks configuration
defines.

## The Checks Configuration

### The reason for the checks configuration

caisson's flake declares only the inputs its configurations are composed with
(caisson-core, nixpkgs-lib, flake-parts), and it deliberately avoids depending on
full `nixpkgs` or development tools like `nix-unit`. Every flake that uses caisson
locks the inputs of caisson's `flake.nix`. The checks configuration brings in the
heavier dependencies of the checks without adding them to caisson's `flake.nix`.

### How the extra dependencies load

The top configuration declares the checks configuration with the dependencies of
`eval-data-dirs/flake-pins/dev-dependencies`:

```nix
caisson.children.flake-parts.checks =
  lib.caisson.flake-parts.mkConfiguration {
    dependencies =
      lib.caisson.pins.flake-compat
        lib.caisson.evalDataDirs.flake-pins.dev-dependencies;
  };
caisson.exported.flake-parts = _: { };
```

`pins.flake-compat` resolves the lock of the dependencies flake the way
flake-compat does and returns its inputs as pinned dependencies, each flake
input with its outputs, without evaluating the dependencies flake itself. It
does not go through `builtins.getFlake`, which cannot handle paths in pure
evaluation mode, and it stays safe under read-only evaluation
(`nix flake check --no-build`).

The flake-parts integration adds those dependencies to the dependencies of the
top configuration, and the `inputs` of the checks configuration hold both. For a name
that `flake.lock` pins as well (caisson-core, flake-parts, nixpkgs-lib),
`inputs` hold the pin of `flake.lock`, and the manifest of the checks
configuration records the entry of
`eval-data-dirs/flake-pins/dev-dependencies` under `shadowedDependencies`.
That entry still serves the `follows` lines of
`eval-data-dirs/flake-pins/dev-dependencies/flake.nix`, which can name only
the inputs of that file. So the checks evaluate caisson with the pins every
flake that uses caisson gets.

The top configuration gathers the checks of the checks configuration whatever its
`caisson.exported.flake-parts` selector exports. The selector `_: { }` exports
nothing of the checks configuration, so a flake that lists caisson in
`projects` uses the exports of caisson without evaluating the checks
configuration or reading `eval-data-dirs/flake-pins/dev-dependencies`. The
`checks-evaluation-consumer` check shows it, with a producer whose checks
configuration has dependencies that throw when they are forced.

### Checks configuration module structure

Inside the checks configuration, `inputs` holds the dependencies of the top
configuration and those of `eval-data-dirs/flake-pins/dev-dependencies`. `self` is the
flake of the checks configuration. The checks refer to caisson's source tree as
`lib.caisson.root.path`, the `./.` that flake.nix gives the root reader.
Using it forces nothing of the flake's outputs. Forcing `self` needs the
flake's output names, which come from the registries, so a use of `self`
that a registry depends on recurses. A use of `self` in a check's value does
not recurse, but the check `self-out-path` refuses both, since it does not
tell them apart. Five fixtures are registered as eval data directories of the kind
`tests`, such as `lib.caisson.evalDataDirs.tests.integration`: the flakes
under `tests/integration`, `tests/system-manager/sequence.nix`,
`tests/pinned-world`, `tests/hjem-system`, and
`tests/eval-weight/baseline.json`. Each is a link in `eval-data-dirs/tests`
to its directory under `tests/`. The checks refer to the other files under
`tests/`, such as `tests/unit` and the VM tests, under
`lib.caisson.root.path`. The checks get caisson itself as `caisson`, the
flake of caisson evaluated from that source tree with `callConsumerFlake` over `inputs`, as a
flake that lists caisson as an input gets it. The module has a full
flake-parts evaluation context with its `perSystem`, `imports`, etc. Its
`containerTests` and `nestedVmTests` outputs are not checks: the top configuration
publishes them under the same names, and the workflows build them by name.

## Evaluating Consumer Flakes with `callConsumerFlake`

### The pattern

For each test or example flake, `configs/flake-parts/checks` builds a call:

```nix
consumerPool = {
  inherit (inputs) flake-parts nixpkgs nixpkgs-lib nix-unit;
  deps = self;
  parent = caisson;
};
callConsumer = args: lib.caisson.callConsumerFlake ({ pool = consumerPool; } // args);

unitTestOutputs = callConsumer { path = lib.caisson.root.path + "/tests/unit"; };
```

`callConsumerFlake` imports the directory's `flake.nix` as a plain Nix
expression and applies its `outputs` function to explicitly constructed
inputs. Each input the flake declares resolves by name: an entry in
`overrides` wins, then a `follows` chain, then the `pool`; a name that
resolves nowhere throws. `follows = ""` is the flake itself, as in Nix. Nothing is fetched and no lockfile is read or
written. The [library reference](https://nix-caisson.org/docs/reference/lib.html) documents the full
signature.

The imported `flake.nix` is not a resolved flake: it has no resolved inputs, no
`outPath`, no `self`. `callConsumerFlake` supplies each piece:

- **`self`** becomes a lazy fixpoint over the outputs, as in normal flake
  evaluation, where `self` is always a lazy reference to the flake's
  outputs.
- **`outPath`** is set to the evaluated directory. This matters because config
  modules use relative paths (the unit test config imports
  `../../../lib-overlays.nix`), and those resolve against `outPath`.
- **`inputs`** is attached to the result so the outputs attrset matches the
  shape of a normally resolved flake.

`overrides` carries per-flake injections. The lib-consumer-chain tests use it
to thread markers and to hand the middle flake's evaluated outputs to the
final consumer, and the example flakes use `overrides.caisson = caisson` so the
example consumes the current source tree.

### The `deps` mapping

In standalone mode, the test flakes declare `deps.url` as a `path:` reference
to `eval-data-dirs/flake-pins/dev-dependencies` and use `follows` to pull
inputs through it (e.g., `nixpkgs.follows = "deps/nixpkgs"`). The `deps`
input is the shared dependencies flake, and `follows` resolution means a test
flake ends up with `deps.inputs.nixpkgs`, `deps.inputs.nix-unit`, etc.

In the checks configuration, the pool provides `deps = self`, the flake of the
checks configuration, whose `inputs` are the inputs of the checks configuration
and whose out path is caisson's source tree. `callConsumerFlake` resolves
`follows = "deps/nixpkgs"` to `deps.inputs.nixpkgs`, so `deps/nixpkgs`,
`deps/nix-unit` and the rest resolve to the inputs of the checks
configuration. Those are the inputs of the dependencies flake, except
the names `flake.lock` pins as well, which resolve to the pins of `flake.lock`.

## Unit Testing with nix-unit

### A downstream composition

The unit test flake (`tests/unit/flake.nix`) composes the way a downstream
consumer that pins its caisson-core revision does: with a `caisson-core`
input of the test flake, registering caisson's overlay and module files from the parent's
source path with the directory readers. It calls caisson-core's `mkLib`, since
caisson is what it composes, so its arguments take the directory readers from
`lib.caisson-core`: `libOverlays` receives a library that holds caisson-core alone.

```nix
core = inputs.caisson-core.lib.caisson-core;
pins = import (parent.outPath + "/lib-overlays/framework/pins");
roots = import (parent.outPath + "/lib-overlays/framework/roots.nix");
lib = core.mkLib {
  dependencies = pins.flake inputs;
  root = roots.flake inputs ./.;
  modules = lib: lib.caisson-core.mkModules (parent.outPath + "/modules");
  libOverlays = lib: lib.caisson-core.mkLibOverlays (parent.outPath + "/lib-overlays");
};

lib.caisson.flake-parts.mkTopConfiguration {
  configModule = lib.caisson.flake-parts.mkModule ./configs/flake-parts/unit-tests;
};
```

The `parent` input is caisson's source tree, declared `flake = false`:
evaluating a flake input's value applies its outputs function, which would
force the `caisson-core` input of caisson inside the nix-unit sandbox, where
nothing can fetch. A source-only input carries the path and applies nothing. The
overlay files register from that path because a flake cannot reference files
outside its source tree, and the modules register with them: an overlay
registered from its file uses the registry of the composition that
registered it (the `core` of its class, for example), so the two go together.

The tests are not only testing library functions in isolation; the composition
and `lib.caisson.flake-parts.mkTopConfiguration` path is the same path a downstream consumer exercises, so they
verify that the framework's composition machinery works end-to-end.

### nix-unit integration

The test flake's config module (`tests/unit/configs/flake-parts/unit-tests/default.nix`)
imports the nix-unit flake-parts module:

```nix
imports = [ inputs.nix-unit.modules.flake.default ];
```

This module adds these key options:

- `flake.tests`: a nested attrset of test groups, each containing named tests
  with `{ expr; expected; }` pairs
- `perSystem.nix-unit.inputs`: the inputs to pass to nix-unit for evaluation

The config sets these:

```nix
flake.tests = import ../../../lib-overlays.nix { inherit inputs lib; };

perSystem.nix-unit = { inherit inputs; };
```

The nix-unit module generates a check derivation (`checks.<system>.nix-unit`) that
invokes the `nix-unit` binary against the test attrset, wiring each declared
input to a store path with `--override-input`; the evaluation runs inside the
build sandbox, which is why every value a test forces must be reachable
without fetching. Each `expr` is evaluated and compared to its `expected`
value.

### Test attrset structure

`tests/unit/lib-overlays.nix` returns a nested attrset where:

- Top-level keys are test groups (e.g., `libExport`, `importApply`, `mkModule`,
  `mkLibOverlay`, `mkLib`)
- Each group contains named tests as `{ expr; expected; }` pairs

The `lib` argument is the composed library from the unit test flake (which includes
the registered caisson overlays), so the tests exercise the library as it would
appear to a consumer.

## Integration Testing

### Purpose

Integration test flakes verify that caisson works correctly when consumed as a
dependency: that `mkLib`, `lib.caisson.flake-parts.mkTopConfiguration`, class-keyed module registration, and
module composition behave as expected from a consumer's perspective.

### Structure

Each integration test is a standalone flake under `tests/integration/<name>/` that:

1. Takes `parent` (caisson's evaluated outputs, from the pool) as an input
2. Calls `parent.lib.caisson.mkLib { dependencies = parent.lib.caisson.pins.flake inputs; root = parent.lib.caisson.roots.flake inputs ./.; ... }` to bootstrap
3. Uses `lib.caisson.flake-parts.mkTopConfiguration` to compose a flake
4. Defines a `checks.<system>.<name>` derivation that succeeds if composition
   worked

For example, `basic-composition` defines a trivial check that proves composition
succeeded:

```nix
checks.composition-success =
  pkgs.runCommand "composition-success" { }
    "echo 'composed successfully' > $out";
```

`minimal-consumer` goes further by also exercising `flakeModules.default` and
the `lib` flake output. It asserts that the `lib` output holds the lib overlay
of the flake under the `name` the composition declares on `mkLib`, and the
flake's manifest as `lib.caisson.evalManifest`. `module-class-export` tests the generic
module class system: it registers modules under synthetic classes via the
`modules` attrset, configures per-class export controls, and asserts that
enabled classes appear in `flake.modules` while disabled classes have their
module content suppressed. `lib-consumer-chain` evaluates a consumer
chain (caisson, a middle flake, a final consumer) to verify that exported
overlays and modules compose transitively.

Integration flakes get caisson through `parent`, which in the checks
configuration is the flake of caisson evaluated from its source tree over the
pins of `flake.lock`, so unlike the unit tests they exercise the exported
outputs exactly as a published consumer would.

## Shared Dependencies Flake

`eval-data-dirs/flake-pins/dev-dependencies/flake.nix` declares the
development-time inputs shared by the test and example flakes:

```nix
inputs.caisson-core.url = "github:nix-caisson/caisson-core";
inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
inputs.flake-parts.url = "github:hercules-ci/flake-parts";
inputs.nix-unit.url = "github:nix-community/nix-unit";
inputs.nixpkgs-lib.url = "github:nix-community/nixpkgs.lib";
inputs.treefmt-nix.url = "github:numtide/treefmt-nix";
```

Its `outputs` is empty. It exists for these reasons:

1. **Source of the extra dependencies:** The checks configuration and the
   formatter partition read it through `pins.flake-compat` to bring these
   inputs into their evaluation without adding them to caisson's main
   `flake.nix`.

2. **`follows` target for test flakes:** The standalone test flakes use
   `nixpkgs.follows = "deps/nixpkgs"` (etc.) to share the same locked versions
   as the dependencies flake, avoiding duplicate fetches when evaluating
   standalone.

3. **Single lockfile:** All development dependencies are locked in
   `eval-data-dirs/flake-pins/dev-dependencies/flake.lock`, making version
   management straightforward. The test flakes' lockfiles are gitignored;
   standalone use generates them locally, and the `follows` wiring resolves
   them to the same versions.

The dependencies flake uses `follows` internally to deduplicate transitive inputs
(e.g., `inputs.treefmt-nix.inputs.nixpkgs.follows = "nixpkgs"`).

## Example Flakes

The checks configuration also wires in example flakes (e.g., `examples/literate-flake/`)
through the same `callConsumer` calls, with `overrides.caisson = caisson`. These are
both documentation and regression tests: if the example stops evaluating,
`nix flake check` fails.

## Complete Check Inventory

The checks configuration defines the checks of all test and example flakes in
its `checks.<system>` attrset, and the top configuration gathers them. `nix flake check` runs:

| Check | Source | What it verifies |
|---|---|---|
| `nix-unit` | `tests/unit/` | Library function correctness |
| `composition-success` | `tests/integration/basic-composition/` | Basic flake composition |
| `minimal-consumer-success` | `tests/integration/minimal-consumer/` | Minimal consumption pattern |
| `minimal-consumer-all-outputs` | `configs/flake-parts/checks` (inline) | Consumer exposes `flakeModule` and `lib` |
| `module-class-export-success` | `tests/integration/module-class-export/` | Class-keyed module export and disable |
| `lib-consumer-chain-success` | `tests/integration/lib-consumer-chain/` | Transitive consumption through a middle flake |
| `pkg-overlays-registry-producer` | `tests/integration/pkg-overlays-registry/producer/` | A package set applies the project `default` package overlay and its imports once; the `pkgOverlays` and `overlays` outputs carry the local entries; entries caisson contributed through `projects` are not exported by default |
| `pkg-overlays-registry-consumer` | `tests/integration/pkg-overlays-registry/consumer/` | The consumer package sets apply both defaults, a shared import once, and a named entry only where selected; a project entry leaves only when a selector names it |
| `literate-flake-default` | `examples/literate-flake/` | Example default package builds |
| `literate-flake-greeting` | `examples/literate-flake/` | Example greeting package builds |
| `debug-disabled` | `configs/flake-parts/checks` (inline) | caisson's flake publishes no `debug` output |
| `checks-evaluation-consumer` | `tests/integration/checks-evaluation/` | A consumer uses the exports of a producer whose checks configuration is declared with dependencies that throw when they are forced, and the producer evaluates neither that configuration nor those dependencies; the `checks` output of the producer forces them and throws. The checks configuration declares the checks of the consumer with `caisson.checks.checks-evaluation.top` |
| `pinned-world` | `configs/flake-parts/checks` + `tests/pinned-world/` | caisson composed with the pinned upstream world (nixpkgs, home-manager, colmena, disko, nix-darwin, hjem, terranix, system-manager) evaluates end to end; the `drift` workflow runs the same check against advanced pins |
| `hjem-system` | `configs/flake-parts/checks` + `tests/hjem-system/` | The manifest file of a hjem configuration nested in a NixOS configuration builds, which checks it against hjem's schema with `cue vet`, and so do the units that activate it, which runs shellcheck on their scripts |
| `darwin-system` (aarch64-darwin) | `configs/flake-parts/checks` + `tests/darwin-system/` | The nix-darwin configurations of the pinned-world suite, declared through the nix-darwin integration, build: the bare nix-darwin configuration, and a nix-darwin configuration that declares a home-manager configuration and a hjem configuration; the `darwin-build` job of the check workflow builds them on a macOS runner |
| `drift-message` | `configs/flake-parts/checks` + `tests/drift-message/` | The drift check of a configuration prints its warning, with the text quoted for the shell, when the marker of the configuration above differs |
| `activation-vm` | `configs/flake-parts/checks` + `tests/activation-vm/` | A NixOS VM is switched between two versions and back. The NixOS configuration of the VM activates its Nix profiles and the home-manager and hjem configurations nested in that NixOS configuration, through the units of each, and puts a profile changed by hand back |
| `nix-unit-integration` | `configs/flake-parts/checks` + `tests/nix-unit/` | The nix-unit integration in a flake-parts top configuration evaluated for x86_64-linux and aarch64-linux. The check record holds the check `unit` of each nix-unit configuration for both systems, with the category `unit`. The check of a passing configuration builds, so nix-unit runs its cases over the library composed again in the build sandbox. The check of a failing configuration fails to build, and its log names the failing case. In the sandbox, the cases of `sandbox-records` evaluate the declared default updater, the fixed names of the root, and a `pin` on each pinned source whose fields fail when forced, and the test asserts the same values outside the sandbox |
| `nixos-test-vm` | `configs/flake-parts/checks` + `tests/nixos-test-vm/` | A NixOS test of the nixos-test integration, nested in a NixOS configuration, runs in a VM. The test takes the module registered under its name. Its node writes the host name of the NixOS configuration that declares the test |
| `user-packages-vm` | `configs/flake-parts/checks` + `tests/user-packages-vm/` | A NixOS VM installs the packages of the home-manager configurations that set `caisson.useUserPackages` in `/etc/profiles/per-user/<user>`. Each switch between two versions, and a boot, changes those packages, also for a user who has no home directory yet. The activation of each such home-manager configuration links its files and records the generations that `home-manager generations` lists. A home-manager configuration without the option installs its packages into `~/.nix-profile` |
| `nestedVmTests.x86_64-linux.microvm-host-vm`, built by name | `configs/flake-parts/checks` + `tests/microvm-host-vm/` | A guest of a caisson-microvm configuration on cloud-hypervisor, on nested KVM, which the host runs through caisson's `microvm-host` NixOS module and the units of microvm.nix's host module: after `systemctl start microvm@probe.service` the unit is active, and the guest answers on its vsock port through the socket of its hybrid vsock. On a CI runner, which is itself a VM, the guest is three levels deep and does not boot within the start timeout, so no workflow builds it. We recommend building it by name on a machine with KVM before merging a change to `microvm-host` or the microvm integrations: `nix build -L '.#nestedVmTests.x86_64-linux.microvm-host-vm'` |
| `system-manager-vm-<distribution>` | `configs/flake-parts/checks` + `tests/system-manager/vm.nix` | A system-manager configuration, activated through sequences of changes in a VM of Ubuntu 22.04 or Debian 12 booted from the cloud image of the distribution, applies its profiles, its home-manager configurations and its hjem configuration, and a home-manager configuration activated by hand for another version warns of the drift |
| `containerTests.x86_64-linux.system-manager-<distribution>`, built by name | `configs/flake-parts/checks` + `tests/system-manager/container.nix` | The same sequences in a container of each distribution of `tests/system-manager/container-distros.nix`; the container needs `auto-allocate-uids`, so the `system-manager-container` job of the check workflow builds each by name |
| `argument-errors` | `configs/flake-parts/checks` + `tests/argument-errors/` | The argument error of every entry point comes from Nix itself, raised at the call site with no frame of caisson |
| `deferred-errors` | `configs/flake-parts/checks` + `tests/deferred-errors/` | The errors of deferred configurations and the NixOps4 integrations carry their text: `caisson-deferred: needs <path>` with the member path from the root, and the errors that refuse members or outputs named from outputs, a name declared as composite and resource, a root of the `nixops4` integration that is a resource, and a second root |
| `nixpkgs-options` | `configs/flake-parts/checks` + `tests/nixpkgs-options/`, run by `tests/deferred-errors/check.sh` | A NixOS, nix-darwin, system-manager, home-manager, or nixvim configuration whose module defines `nixpkgs.hostPlatform` (`nixpkgs.config` for home-manager), plainly or under `mkForce`, or `nixpkgs.overlays`, fails with the refusal that names the option and the inline module that defines it |
| `impure-evaluation` | `configs/flake-parts/checks` + `tests/impure-evaluation/` | `roots.git` gives the revision or the dirty marks of the git working tree that holds a directory, `pins.npins` fetches each pin under the store name npins gives it and replaces a pin with the local path in `NPINS_OVERRIDE_<name>`, and `lib.caisson.nixpkgs.mkTopPkgSet` gives the set of another system, named by `system` or `localSystem`, where the current system has none, and the `self` of a flake-parts top configuration has the source-info names Nix gives a git flake, clean and dirty, and a path flake |
| `read-only-evaluation` | `configs/flake-parts/checks` + `tests/read-only-evaluation/` | A configuration reads the entries of `evalDataDirs` through their paths, and computes a derivation whose `src` is an entry of `sourceDirs`, in a read-only evaluation with no entry in the store, the conditions of `nix flake check --no-build` |
| `self-out-path` | `configs/flake-parts/checks` + `tests/self-out-path.sh` | No Nix file refers to the source tree through `self`, as `self.outPath` or `self + "/..."`, except the pin reader and the root reader that flake.nix passes its `inputs` to, and the flake caller's unit test fixtures. The checks refer to the tree as `lib.caisson.root.path` |
| `source-argument-comments` | `configs/flake-parts/checks` + `tests/source-argument-comments.sh` | The comment beside each source argument that an entry point takes, such as `ecosystemSrc ? null`, calls the argument a function of the dependencies passed to mkLib |
| `nixops4-discovery` | `configs/flake-parts/checks` + `tests/nixops4-discovery/` | The discovery program of a NixOps4 root builds, with one state resource and with two, and prints, from recorded state dumps, the output values at the paths the root names in `argsNeeded` |
| `eval-weight` | `configs/flake-parts/checks` + `tests/eval-weight/` | Framework evaluation cost held to committed ceilings ([guide](https://nix-caisson.org/docs/eval-weight.html)) |
