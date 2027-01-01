# SPDX-License-Identifier: MIT
#
# This file is the function `mkVolatileCheck`. It returns the
# derivation of a check whose category is volatile: a check whose result
# depends on something outside the build, such as a service reached
# over the network.
#
# A configuration declares such a check with the derivation it returns,
# in a category that it declares volatile:
#
#   caisson.checkCategories.online = {
#     description = "A service answers.";
#     volatile = true;
#   };
#   caisson.checks.mirror-answers = {
#     category = "online";
#     derivation = lib.caisson.mkVolatileCheck {
#       inherit pkgs;
#       name = "mirror-answers";
#       program = pkgs.writeShellApplication {
#         name = "mirror-answers";
#         runtimeInputs = [ pkgs.curl ];
#         text = ''
#           curl --fail --silent \
#             --cacert ${pkgs.cacert}/etc/ssl/certs/ca-bundle.crt \
#             https://mirror.example.org/health
#         '';
#       };
#     };
#   };
#
# The derivation is a fixed-output derivation. Nix lets the builder of
# a fixed-output derivation reach the network, and in exchange the
# derivation declares the hash of its output in advance. The builder
# runs the program. When the program exits with status 0, the builder
# writes the pass marker, a file holding the line `pass`, as its
# output. When the program fails, the build fails and leaves nothing in
# the Nix store.
#
# Nix computes the store path of the output of a fixed-output
# derivation from its name and the declared hash alone. Every pass
# marker has the same hash, so the name tells markers apart. The name
# is `<name>-<identity>`, where `<identity>` is the first 32
# characters of the SHA-256 hash, in hexadecimal, of every other
# attribute of the derivation: the system, the builder, its arguments,
# the program as the full path of the executable, and `impureEnvVars`.
# The identity of a marker is therefore what the build runs and how:
# two checks share a marker only when their builds run the same
# executable with the same builder, for the same system, with the same
# variables passed to it. Two executables of one store path give two
# markers, and so do one program run with different `impureEnvVars`.
# A change to the program, or to anything its store path depends on,
# gives a new store path for the program and so a new marker. While
# the build stays the same, the marker path stays the same, and a
# marker already in the store, or in a cache, counts as a pass without
# the program running. A tool that runs the check again builds the
# marker with substitution off and `--rebuild`, as
# `topside check build --rerun-volatile` does.
#
# Arguments:
#
# - `pkgs`: the package set for the system of the check. The builder
#   is the bash of this set, and the derivation is built for its host
#   platform.
# - `name`: the name of the check, the first part of the name of the
#   marker.
# - `program`: the executable the check runs, with no arguments. It is
#   one of:
#   - a derivation with `meta.mainProgram`, such as the derivation
#     `pkgs.writeShellApplication` returns, whose executable
#     `lib.getExe` names;
#   - a derivation without `meta.mainProgram` whose output is an
#     executable file, such as the derivation `pkgs.writeShellScript`
#     returns;
#   - a string naming an executable inside a store path, such as
#     `"${pkgs.curl}/bin/curl"`;
#   - a path, which Nix copies into the store.
#   The builder sets no `PATH`, so the program reaches only the
#   commands it names by store path or puts on its `PATH` itself, as
#   `pkgs.writeShellApplication` does with its `runtimeInputs`. A
#   program that reaches a server over TLS names a CA bundle, such as
#   that of `pkgs.cacert`, since the build sandbox has none.
# - `impureEnvVars`: the names of the environment variables of the Nix
#   process that runs the build which Nix passes on to the builder.
#   With a Nix daemon, that process is the daemon. Of the machine that
#   builds the check, the program reaches the network and these
#   variables.
#
# The derivation is a plain `derivation`, so its `drvAttrs` hold the
# attributes above, and the store paths it depends on are the context
# of those attributes: the bash of `pkgs` and the program.
{
  pkgs,
  name,
  program,
  impureEnvVars ? [ ],
}:
let
  programPath =
    if pkgs.lib.isDerivation program && program ? meta.mainProgram then
      pkgs.lib.getExe program
    else
      "${program}";
  # The attributes of the derivation that make up the identity of the
  # marker.
  build = {
    inherit (pkgs.stdenv.hostPlatform) system;
    builder = "${pkgs.bash}/bin/bash";
    args = [
      "-c"
      ''"$program" && printf 'pass\n' > "$out"''
    ];
    program = programPath;
    inherit impureEnvVars;
  };
  identity = builtins.substring 0 32 (builtins.hashString "sha256" (builtins.toJSON build));
in
if builtins.match "${builtins.storeDir}/[0-9a-z]{32}-.*" programPath == null then
  throw ''
    caisson: mkVolatileCheck: the program of the check `${name}` is
    ${builtins.toJSON (builtins.unsafeDiscardStringContext programPath)}, which is not
    inside the Nix store. A pass marker stands for a program of the Nix store. Pass a
    derivation, a path, or a string inside a store path, such as `lib.getExe` of a
    package.
  ''
else
  derivation (
    build
    // {
      name = "${name}-${identity}";
      outputHashMode = "flat";
      outputHashAlgo = "sha256";
      outputHash = builtins.hashString "sha256" "pass\n";
    }
  )
