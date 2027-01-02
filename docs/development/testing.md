# caisson Testing

If you need to modify the test infrastructure itself (e.g., adding a new test
flake, changing how checks are wired, or debugging the evaluation of the
checks configuration), see [testing-architecture.md](testing-architecture.md) for how the
plumbing works.

## Unit Testing

- **Framework:** nix-unit, integrated into flake checks via flake-parts.
- **Scope:** Pure functions, library overlays, and module logic.
- **Location:** `tests/unit/`
- **Canonical Pattern:** See `tests/unit/lib-overlays.nix` for the standard test structure.
- **Execution:**
  ```bash
  # Run all checks (includes unit tests)
  nix flake check

  # Run a specific check
  nix build .#checks.<system>.<checkName> -L
  ```

## Pinned-World Suite

- **Scope:** caisson composed with concrete pinned versions of the upstream
  world (nixpkgs, home-manager, colmena, disko, nix-darwin, hjem,
  terranix, system-manager) and exercised end to end: a home-manager
  configuration, a NixOS configuration that declares home-manager
  configurations, a colmena hive, disk layouts with the NixOS
  configurations installed onto them, a nix-darwin configuration
  evaluated for aarch64-darwin with and without a nested home-manager
  configuration and hjem configuration, hjem configurations declared in
  the top configuration of the test flake and in a NixOS configuration, a
  terranix and a system-manager configuration, and the composition
  guarantees of the real exported overlays. The `hjem-system` check
  builds the manifest file of the hjem configuration nested in the NixOS
  configuration, which checks it against hjem's schema, and the units
  that activate it, which runs shellcheck on their scripts. The
  nix-darwin configurations of the suite are also the
  check for aarch64-darwin, `checks.aarch64-darwin.darwin-system`, which the
  `darwin-build` job of the check workflow builds on a macOS runner. Every upstream expectation caisson relies on is a probe here.
- **Location:** `tests/pinned-world/default.nix`; the pins in
  `eval-data-dirs/flake-pins/dev-dependencies/flake.lock`.
- **Mechanism:** The checks configuration forces the suite's `summary` at
  evaluation time as the `pinned-world` check, so `nix flake check` runs it
  at the committed pins and a change to caisson is judged against the last
  known good world. `summary` takes each probe from a separate call of
  the suite, so the evaluator frees the configurations of a probe before
  it runs the next probe. The `drift` workflow runs daily on `main`, advances the
  pins in the working tree without committing, and builds the same check
  against today's upstreams; its badge is on the README. Red there means an
  upstream moved and broke an expectation, and the committed pins move in
  the commit that fixes it.
- **Execution:**
  ```bash
  nix build .#checks.<system>.pinned-world -L

  # Against today's upstreams, the way the drift workflow does:
  nix flake update --flake ./eval-data-dirs/flake-pins/dev-dependencies
  nix flake update caisson-core flake-parts nixpkgs-lib
  nix build .#checks.<system>.pinned-world -L
  git checkout -- eval-data-dirs/flake-pins/dev-dependencies/flake.lock flake.lock
  ```

## Argument Errors (Trace Shape)

- **Scope:** The argument error of every entry point (`mkConfiguration`,
  its `WithEcosystemArgs` variant, `nixos.mkConfigurationFull`, the colmena
  node constructors) is Nix's function-argument error, raised at the
  call site: between `error:` and the message stands the call site and
  no frame of caisson.
- **Location:** `tests/argument-errors/check.sh`
- **Mechanism:** nix-unit matches error messages and cannot match frames, so
  the script runs the real evaluator (`nix eval`) against each entry point
  with a wrong call and reads the trace. The `argument-errors` check runs
  it in the sandbox over a library composed from store paths.
- **Execution against the flake's library, from a checkout:**
  ```bash
  tests/argument-errors/check.sh \
    'let f = builtins.getFlake "path:'"$PWD"'"; in f.lib' --impure
  ```

## Deferred Configuration Errors (Message Text)

- **Scope:** The text of the errors of deferred configurations and the
  NixOps4 integrations. A tool tells an arg it lacks from a failure by
  `caisson-deferred: needs <path>`, and `builtins.tryEval` in the
  pinned-world suite reports only that the evaluation failed.
- **Location:** `tests/deferred-errors/check.sh` and its cases in
  `tests/deferred-errors/cases.nix`.
- **Mechanism:** the script runs `nix eval` on each case and looks for
  the line of text in the message that the case names. The `deferred-errors` check
  runs it in the sandbox over the library of the `argument-errors`
  check and the NixOps4 source.
- **Execution against the flake's library, from a checkout:**
  ```bash
  tests/deferred-errors/check.sh \
    'import '"$PWD"'/tests/deferred-errors/cases.nix {
      lib = (builtins.getFlake "path:'"$PWD"'").lib;
      nixops4 = "<path of the NixOps4 source>";
    }' --impure
  ```

## Refused `nixpkgs` Options (Message Text)

- **Scope:** The refusal of a configuration whose modules define a
  `nixpkgs` option that configures a package set, in each integration
  that hands its evaluator the package set caisson selects: NixOS,
  nix-darwin, system-manager, home-manager, and nixvim, on the pinned
  upstreams, with `nixpkgs.hostPlatform` (`nixpkgs.config` for
  home-manager) defined plainly and under `mkForce`, and
  `nixpkgs.overlays`.
- **Location:** the cases in `tests/nixpkgs-options/cases.nix`, which
  `tests/deferred-errors/check.sh` runs.
- **Mechanism:** as for the deferred configuration errors. The
  `nixpkgs-options` check runs the script in the sandbox over the
  library of the `argument-errors` check and the store paths of the
  pinned upstreams.

## Impure Evaluation (Local Repositories)

- **Scope:** What an impure evaluation gets from caisson, and the trees
  the readers fetch from local repositories: `roots.git` in the
  top-level directory of a git working tree and in a directory below
  it, clean and dirty, `pins.npins` fetching each pin under the store
  name npins' generated default.nix gives it and replacing a pin with
  the local path in `NPINS_OVERRIDE_<name>` as that default.nix does,
  and
  `lib.caisson.nixpkgs.mkTopPkgSet` of a package config that builds no
  set for the current system, called with `system` or `localSystem`,
  and the source-info names of the `self` of a flake-parts top configuration
  against those Nix gives a git flake, clean and dirty, and a path
  flake.
- **Location:** `tests/impure-evaluation/check.sh`
- **Mechanism:** nix-unit evaluates purely and cannot make a git
  repository, so the script makes the repositories and runs `nix eval
  --impure` on each case. The `impure-evaluation` check runs it in the
  sandbox over the library of the `argument-errors` check.
- **Execution against the flake's library, from a checkout:**
  ```bash
  tests/impure-evaluation/check.sh \
    'let f = builtins.getFlake "path:'"$PWD"'"; in f.lib' --impure
  ```

## Read-Only Evaluation (Data Directories)

- **Scope:** The entries of `evalDataDirs` and `sourceDirs`, read by a
  configuration in a read-only evaluation, the mode
  `nix flake check --no-build` runs in, with no entry in the store. A
  configuration reads the pins of a flake and a key file through eval
  data directories, reads a file of a source directory through its
  path, and computes a derivation whose `src` is a source directory. A
  read through a store copy of an eval data directory or of a source
  directory fails with "is not valid", which shows that the copies are
  not in the store.
- **Location:** `tests/read-only-evaluation/check.sh`
- **Mechanism:** nix-unit evaluates with a writable store, so the
  script writes a tree whose files hold a value made for the run and
  runs `nix eval --impure --read-only` on each case. The
  `read-only-evaluation` check runs it in the sandbox. Its library is
  composed from store paths: caisson-core's `mkLib` over the modules
  and lib overlays of caisson, with the `evalDataDirs` and
  `sourceDirs` that `defaultDirs` reads under the root of that tree.
  Its nixpkgs-lib dependency is an attribute set whose `outPath` is
  the store path as a string, as a pin reader gives it, because a path
  in its place would be copied to the store, which a read-only
  evaluation does not do.

## Volatile Checks (Builds in the Local Store)

- **Scope:** The derivation `lib.caisson.mkVolatileCheck` returns, built:
  a check whose program passes writes its pass marker at the output
  path its derivation declares, building it again with `--rebuild`
  keeps the marker, and a check whose program fails leaves no marker in
  the store. Two checks of one name whose programs are two executables
  of one store path have two markers, and the failing one fails after
  the passing one has built. A program passed as the derivation
  `pkgs.writeShellApplication` returns runs and passes. The pinned-world suite holds what evaluation shows of the
  derivation: its name, its fixed output and its `drvAttrs`.
- **Location:** `tests/volatile-checks/check.sh` and the checks it
  builds in `tests/volatile-checks/default.nix`.
- **Mechanism:** the script runs `nix build` on each check and reads the
  store afterwards with `nix path-info`. A check of `nix flake check` is
  a build and cannot do either, so the `volatile-checks` job of the
  check workflow runs the script on the runner.
- **Execution, from a checkout:**
  ```bash
  tests/volatile-checks/check.sh
  ```

## Integration Testing (Test Flakes)

- **Scope:** Module composition, end-to-end evaluation, and build success.
- **Location:** Sub-directories within `tests/integration/` (e.g., `tests/integration/basic-composition/flake.nix`).
- **Mechanism:** Nested Nix flakes that import caisson as an input and verify that modules behave as expected when consumed.
- **Canonical Pattern:** See `tests/integration/basic-composition/` for the standard structure.

## Test Coverage

- Every library function and major module logic path must have corresponding unit tests.
- Major features and module changes must be verified by a corresponding test flake.
- Use nix-unit coverage tools to ensure new functions are exercised by tests.
