# SPDX-License-Identifier: MIT
#
# The pkgs-dependent tooling: helpers that need a package set at use
# time. The composition machinery lives in caisson-core (the
# caisson-core input) and reaches composed libraries as the
# `caisson-core` namespace mkLib composes in.
{ mkLibOverlay, ... }:

{

  # The library of nixpkgs, which this overlay calls through the
  # composed library, imported by key so it is composed wherever
  # this is.
  imports = [ ((mkLibOverlay ../nixpkgs-lib) // { key = "nixpkgs-lib"; }) ];

  overlay = final: prev: {

    caisson = (prev.caisson or { }) // {

      eval-weight = ((prev.caisson or { }).eval-weight or { }) // import ./eval-weight { lib = final; };

      /**
        Reads a file from a derivation's output without building the
        derivation during evaluation. It returns the read value, taken
        from a copy committed to the source tree, and a check that fails
        when the derivation's output drifts from that copy.

        Reading `"${drv}/file"` during evaluation builds `drv` during
        evaluation, and `nix flake check --no-build` refuses that. The
        `value` this function returns is `normalize` applied to the
        contents of `memo`, a file in the source tree, so evaluation
        builds nothing. The `check` derivation builds `drv`, applies
        `canonicalize` to `${drv}/${subpath}`, and compares the result
        with `memo` byte for byte. It fails with a diff when they differ.
        `memo` is stored in canonical form, so `normalize` and
        `canonicalize` describe the same equivalence, one in Nix and one
        in shell.

        # Inputs

        Takes an attribute set with these attributes:

        `pkgs` (AttrSet; _required_)

        : The package set that builds the check.

        `drv` (Derivation; _required_)

        : The derivation whose output is read.

        `subpath` (String; _required_)

        : The path of the file under the output, such as `".config"`.

        `memo` (Path; _required_)

        : The committed copy of the file, in canonical form.

        `normalize` (String -> a; default the identity)

        : The function applied to the contents of `memo` to give `value`.

        `canonicalize` (Null | String; default `null`)

        : A shell snippet that reads the file named `"$1"` and writes its
          canonical form to standard output. Null compares the raw bytes.

        # Type

        ```
        mkMemoizedDerivationRead :: {
          pkgs :: AttrSet;
          drv :: Derivation;
          subpath :: String;
          memo :: Path;
          normalize? :: String -> a;
          canonicalize? :: Null | String;
        } -> {
          value :: a;
          check :: Derivation;
        }
        ```

        # Examples

        ```nix
        settings = lib.caisson.mkMemoizedDerivationRead {
          inherit pkgs;
          drv = pkgs.my-tool;
          subpath = "etc/settings.conf";
          memo = ./settings.conf.memo;
          canonicalize = ''sort "$1"'';
        };
        # settings.value is the committed file, and settings.check
        # fails when the built file differs from it.
        ```
      */
      mkMemoizedDerivationRead = import ./mk-memoized-derivation-read.nix { lib = final; };

      /**
        Builds the derivation of a check whose result depends on something
        outside the build, such as a service on the network. Such a check
        belongs to a category that the configuration declares volatile.

        A configuration declares the check with the derivation this
        function returns. The derivation is a fixed-output derivation.
        Nix lets the builder of a fixed-output derivation use the
        network, and in exchange the derivation declares its output hash
        in advance. The builder runs the program with no arguments. When
        the program exits with status 0, the builder writes the pass
        marker, a file holding the line `pass`, as its output. When the
        program fails, the build fails and leaves nothing in the store.

        The builder sets no `PATH`, so the program names the commands it
        runs by store path, or puts them on its `PATH` itself, as
        `pkgs.writeShellApplication` does with `runtimeInputs`. The build
        sandbox has no CA bundle, so a program that uses TLS names one,
        such as the bundle of `pkgs.cacert`.

        Nix computes the output path of a fixed-output derivation from its
        name and the declared hash alone, and every pass marker has the
        same hash. The marker is named `<name>-<identity>`. The identity
        is a hash of the derivation's other attributes: the system, the
        builder, its arguments, the full path of the program, and
        `impureEnvVars`. Two checks share a marker only when their builds
        run the same executable with the same builder, for the same
        system, with the same variables passed to it. Two executables in
        the same store path have different markers. While the build stays
        the same, the marker path stays the same. A marker already in the
        store, or in a cache, counts as a pass without the program
        running. `topside check build --rerun-volatile` builds the marker
        again with substitution off and `--rebuild`.

        # Inputs

        Takes an attribute set with these attributes:

        `pkgs` (AttrSet; _required_)

        : The package set for the system of the check. The builder is its
          bash, and the derivation is built for its host platform.

        `name` (String; _required_)

        : The name of the check, the first part of the marker's name.

        `program` (Derivation | String | Path; _required_)

        : The executable that the check runs. It is one of:

          - a derivation with `meta.mainProgram`, such as the derivation
            `pkgs.writeShellApplication` returns, whose executable
            `lib.getExe` names;
          - a derivation without `meta.mainProgram` whose output is an
            executable file, such as the derivation
            `pkgs.writeShellScript` returns;
          - a string naming an executable inside a store path, such as
            `"${pkgs.curl}/bin/curl"`;
          - a path, which Nix copies into the store.

          A program outside the Nix store is refused.

        `impureEnvVars` ([String]; default `[ ]`)

        : The environment variables that the Nix process running the
          build passes on to the program.

        # Type

        ```
        mkVolatileCheck :: {
          pkgs :: AttrSet;
          name :: String;
          program :: Derivation | String | Path;
          impureEnvVars? :: [String];
        } -> Derivation
        ```

        # Examples

        This flake-parts configuration declares the category `online` and
        a check in it under `perSystem`:

        ```nix
        { ... }:
        { lib, ... }:
        {
          caisson.checkCategories.online = {
            description = "a service answers";
            volatile = true;
          };

          perSystem =
            { pkgs, ... }:
            {
              caisson.checks.mirror-answers = {
                category = "online";
                derivation = lib.caisson.mkVolatileCheck {
                  inherit pkgs;
                  name = "mirror-answers";
                  program = pkgs.writeShellApplication {
                    name = "mirror-answers";
                    runtimeInputs = [ pkgs.curl ];
                    text = ''
                      curl --fail --silent \
                        --cacert ${pkgs.cacert}/etc/ssl/certs/ca-bundle.crt \
                        https://mirror.example.org/health
                    '';
                  };
                };
              };
            };
        }
        ```
      */
      mkVolatileCheck = import ./mk-volatile-check.nix;

    };

  };

}
