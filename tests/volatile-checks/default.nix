# SPDX-License-Identifier: MIT
#
# The checks tests/volatile-checks/check.sh builds, each the derivation
# `lib.caisson.mkVolatileCheck` returns:
#
# - `passing` and `failing`, for a program that exits with status 0 and
#   for a program that exits with status 1;
# - `probe-pass` and `probe-fail`, two checks named `probe` whose
#   programs are the executables `bin/pass` and `bin/fail` of one
#   package, which exit with status 0 and 1;
# - `application`, for a program that `pkgs.writeShellApplication`
#   returns, passed as the derivation, which exits with status 0.
#
# `nonce` is part of the name of each program, so each run of the
# script builds markers no store holds yet.
#
# caisson is the flake of this checkout, and nixpkgs is the pin of
# eval-data-dirs/flake-pins/dev-dependencies. The script evaluates this
# file with `--impure`, since it reads both flakes with
# `builtins.getFlake` by path.
{ nonce }:
let
  caisson = builtins.getFlake (toString ../..);
  nixpkgs =
    (builtins.getFlake (toString ../../eval-data-dirs/flake-pins/dev-dependencies)).inputs.nixpkgs;
  pkgs = nixpkgs.legacyPackages.${builtins.currentSystem};
  check =
    name: status:
    caisson.lib.caisson.mkVolatileCheck {
      inherit pkgs;
      name = "volatile-checks-${name}";
      program = pkgs.writeShellScript "volatile-checks-${name}-${nonce}" ''
        echo "the program of the check ${name} exits with status ${status}"
        exit ${status}
      '';
    };
  probes = pkgs.runCommand "volatile-checks-probes-${nonce}" { } ''
    mkdir -p $out/bin
    printf '#!${pkgs.runtimeShell}\nexit 0\n' > $out/bin/pass
    printf '#!${pkgs.runtimeShell}\necho the program bin/fail exits with status 1\nexit 1\n' > $out/bin/fail
    chmod +x $out/bin/pass $out/bin/fail
  '';
  probe =
    executable:
    caisson.lib.caisson.mkVolatileCheck {
      inherit pkgs;
      name = "volatile-checks-probe";
      program = "${probes}/bin/${executable}";
    };
in
{
  passing = check "passing" "0";
  failing = check "failing" "1";
  probe-pass = probe "pass";
  probe-fail = probe "fail";
  application = caisson.lib.caisson.mkVolatileCheck {
    inherit pkgs;
    name = "volatile-checks-application";
    program = pkgs.writeShellApplication {
      name = "volatile-checks-application-${nonce}";
      text = "echo the program of the check application exits with status 0";
    };
  };
}
