# SPDX-License-Identifier: MIT
#
# The warning a drift check prints, run. `probe` is the composition of
# tests/hjem-system, which the checks configuration evaluates once for
# this check and the check `hjem-system`.
#
# The nvf configuration `editor` inside the hjem configuration `probe`
# inside the NixOS configuration `probe-nixos`, under a structural
# caisson top, checks, when it is activated on its own, the marker of the
# hjem configuration and then the marker of the NixOS configuration. The
# check runs `activate` of its standalone activation in the build
# sandbox, where neither marker exists, and compares what it prints to
# standard error, up to the activation step that needs a Nix daemon,
# with the warnings the drift check is written to print. The names in
# the warnings are in backticks, which the shell must print and not
# run.
#
# The hjem configuration `probe` inside the NixOS configuration
# `probe-nixos` of the composition (`probe.top`) checks, when it is
# activated on its own, the marker of the NixOS configuration before it
# runs `hjem standalone switch`. The check runs `activate` of its
# standalone activation in the build sandbox in the same way, and the
# switch, which needs a Nix daemon, fails after the warning.
{ probe }:
let
  inherit (probe) pkgs system;

  top = probe.lib.caisson.structural.mkTopConfiguration {
    moduleImports = _lib: [ ];
    configModule =
      { lib, ... }:
      {
        caisson.nixos.configurations.probe-nixos = lib.caisson.nixos.mkConfiguration {
          configModule =
            { lib, ... }:
            {
              imports = [ probe.baseModule ];
              caisson.hjem.configurations.probe = lib.caisson.hjem.mkConfiguration {
                configModule =
                  { lib, ... }:
                  {
                    imports = [ probe.user ];
                    caisson.nvf.configurations.editor = lib.caisson.nvf.mkConfiguration {
                      ecosystemSrc = dependencies: dependencies.nvf;
                      configModule.vim.viAlias = true;
                    };
                  };
              };
            };
        };
      };
  };

  editor = top.nvfConfigurations.${system}.editor.activationPackage;

  hjem = probe.top.hjemConfigurations.probe.caisson.activationPackage;

  expectedHjem = pkgs.writeText "expected-hjem" ''
    WARNING: /etc/caisson/marker.json does not exist.
      the hjem configuration `probe` is nested in the nixos configuration `probe-nixos`,
      and the activation of the nixos configuration `probe-nixos` has not recorded what it applied.
      Activate the nixos configuration `probe-nixos` as this configuration was built with it,
      or set `caisson.drift.warn` to false in the hjem configuration `probe`.
  '';

  expected = pkgs.writeText "expected" ''
    WARNING: /home/probe/.local/state/caisson/markers/hjem-probe.json does not exist.
      the nvf configuration `editor` is nested in the hjem configuration `probe`,
      and the activation of the hjem configuration `probe` has not recorded what it applied.
      Activate the hjem configuration `probe` as this configuration was built with it,
      or set `caisson.drift.warn` to false in the nvf configuration `editor`.
    WARNING: /etc/caisson/marker.json does not exist.
      the nvf configuration `editor` is nested in the nixos configuration `probe-nixos`,
      and the activation of the nixos configuration `probe-nixos` has not recorded what it applied.
      Activate the nixos configuration `probe-nixos` as this configuration was built with it,
      or set `caisson.drift.warn` to false in the nvf configuration `editor`.
  '';
in
pkgs.runCommand "drift-message" { } ''
  export HOME="$TMPDIR/home"
  mkdir -p "$HOME"
  ${editor}/activate 2> stderr || true
  head -n 10 stderr > warning
  diff -u ${expected} warning
  ${hjem}/activate 2> stderr || true
  head -n 5 stderr > warning
  diff -u ${expectedHjem} warning
  touch $out
''
