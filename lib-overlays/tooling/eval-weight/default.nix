# SPDX-License-Identifier: MIT
# Eval-weight measurement harness. Runs a pinned Nix evaluator inside a
# derivation sandbox against explicitly wired inputs, captures the
# NIX_SHOW_STATS counters, and (optionally) gates the deterministic counters
# against a committed baseline. Thunk/value/env/allocation counts are
# reproducible for a fixed lock set and Nix version; CPU and wall-clock
# time are machine-dependent, so they are always reported but not gated.
{ lib }:
let

  gatedMetricsDefault = [
    "nrThunks"
    "nrValues"
    "nrEnvs"
    "nrFunctionCalls"
    "nrPrimOpCalls"
    "totalAllocBytes"
    "nixpkgsEvals"
    "nixpkgsLibEvals"
    "moduleSystemEvals"
  ];

  # Small-integer counters where a single extra occurrence *is* the
  # regression (one more full nixpkgs instantiation, say). These may not
  # rise above the baseline: no growth allowance, no slack. A count below
  # the baseline passes with a note to tighten the baseline.
  exactMetricsDefault = [
    "nixpkgsEvals"
    "nixpkgsLibEvals"
    "moduleSystemEvals"
  ];

  # Flatten the NIX_SHOW_STATS json into a canonical metric set. The first
  # group is deterministic; cpuSeconds/gcHeapBytes/wallMs are informational.
  #
  # The last three are semantic counters derived from NIX_COUNT_CALLS'
  # per-position call counts, keyed by stable anchors, since line
  # numbers shift between nixpkgs revisions:
  # - nixpkgsEvals: calls of the outer lambda of pkgs/stdenv/booter.nix,
  #   the anonymous lambda at column 1 with the lowest line number, one
  #   per stdenv bootstrap. Every full nixpkgs instantiation boots its
  #   stdenv stages, whatever code instantiates it.
  # - nixpkgsLibEvals: calls of makeExtensible' in lib/default.nix, one
  #   per nixpkgs-lib bootstrap (the import cache dedups repeat imports of
  #   the same source, so this counts distinct lib sources evaluated).
  # - moduleSystemEvals: calls of evalModules in lib/modules.nix,
  #   including submodule evaluations.
  extractJq = ''
    {
      nrThunks: .nrThunks,
      nrValues: .values.number,
      nrEnvs: .envs.number,
      nrFunctionCalls: .nrFunctionCalls,
      nrPrimOpCalls: .nrPrimOpCalls,
      totalAllocBytes: .gc.totalBytes,
      nixpkgsEvals: ([(.functions // [])[]
        | select((.file // "" | endswith("pkgs/stdenv/booter.nix"))
                 and .column == 1 and .name == null)]
        | group_by(.file) | map(min_by(.line).count) | add // 0),
      nixpkgsLibEvals: ([(.functions // [])[]
        | select((.file // "" | endswith("/lib/default.nix"))
                 and (.name // "" | startswith("makeExtensible")))
        | .count] | add // 0),
      moduleSystemEvals: ([(.functions // [])[]
        | select((.file // "" | endswith("/lib/modules.nix"))
                 and .name == "evalModules")
        | .count] | add // 0),
      valueBytes: .values.bytes,
      envBytes: .envs.bytes,
      setBytes: .sets.bytes,
      listBytes: .list.bytes,
      symbolCount: .symbols.number,
      cpuSeconds: .cpuTime,
      gcHeapBytes: .gc.heapSize
    }
  '';

in
{

  /**
    Builds a check derivation that measures how much work evaluating one
    or more scenarios takes, and fails when a deterministic metric rises
    above a baseline committed to the repository.
    [Evaluation weight](../eval-weight.md) describes the metrics and the
    workflow.

    The check runs the Nix evaluator `nix` on each scenario in a sandbox
    and records the statistics the evaluator reports. A gate compares
    the metrics of a scenario, or the difference between the metrics of
    two scenarios, with the baseline. A deterministic metric may rise by
    up to `maxGrowth` plus `absSlack`. The metrics in `exactMetrics` may
    not rise at all. A metric that drops below the baseline by more than
    `staleShrinkage` plus `absSlack` passes with a note suggesting a
    tighter baseline. CPU and wall-clock time are reported and never
    gated.

    # Inputs

    Takes an attribute set with these attributes:

    `pkgs` (AttrSet; _required_)

    : The package set that builds the check.

    `name` (String; _required_)

    : The name of the check.

    `scenarios` (AttrsOf { entry :: Path; args? :: AttrSet; }; _required_)

    : The evaluations to measure, by name. The check imports each
      `entry`, a self-contained file, inside the sandbox and applies it
      to `args`, where store paths are absolute-path strings. It forces
      the result strictly, so the entry decides exactly which evaluation
      is measured. An entry that evaluates a flake imports
      `call-flake.nix` from a caisson store path in `args`.

    `gates` ([AttrSet]; default one gate for each scenario)

    : The limits that the check enforces. A gate is
      `{ name; scenario; }`, or `{ name; minuend; subtrahend; }` for the
      difference between two scenarios. A subtraction gate separates the
      cost that caisson adds from the much larger cost of the ecosystem
      under it. A gate that sets `maxGrowth`, `staleShrinkage`, or
      `absSlack` uses that value in place of the argument.

    `baseline` (Null | AttrSet; default `null`)

    : The committed metrics, `{ <gate> = { <metric> = <int>; }; }`. With
      null, the check only measures: it prints the metrics and a baseline
      ready to paste, and passes.

    `maxGrowth` (Float; default `0.10`)

    : The fraction by which a metric may rise above the baseline.

    `staleShrinkage` (Float; default `0.10`)

    : The fraction by which a metric may drop below the baseline before
      the check suggests a tighter baseline.

    `absSlack` (Int; default `4096`)

    : A flat allowance added to every ceiling and floor, for byte counts
      that vary with store path name lengths.

    `gatedMetrics` ([String]; _optional_)

    : The metrics that the gates compare. The default is the
      deterministic counters (`nrThunks`, `nrValues`, `nrEnvs`,
      `nrFunctionCalls`, `nrPrimOpCalls`, and `totalAllocBytes`) and the
      evaluation counts `nixpkgsEvals`, `nixpkgsLibEvals`, and
      `moduleSystemEvals`.

    `exactMetrics` ([String]; _optional_)

    : The metrics of `gatedMetrics` that may not rise above the baseline.
      The default is `nixpkgsEvals`, `nixpkgsLibEvals`, and
      `moduleSystemEvals`.

    `nix` (Derivation; default `pkgs.nix`)

    : The Nix that evaluates the scenarios.

    # Type

    ```
    mkCheck :: {
      pkgs :: AttrSet;
      name :: String;
      scenarios :: AttrsOf {
        entry :: Path;
        args? :: AttrSet;
      };
      gates? :: [AttrSet];
      baseline? :: Null | AttrSet;
      maxGrowth? :: Float;
      staleShrinkage? :: Float;
      absSlack? :: Int;
      gatedMetrics? :: [String];
      exactMetrics? :: [String];
      nix? :: Derivation;
    } -> Derivation
    ```

    # Examples

    ```nix
    checks.eval-weight = lib.caisson.eval-weight.mkCheck {
      inherit pkgs;
      name = "my-flake";
      scenarios.minimal-consumer = {
        entry = ./tests/eval-weight/minimal-consumer.nix;
        args = {
          inherit system;
        };
      };
      baseline = builtins.fromJSON (
        builtins.readFile ./tests/eval-weight/baseline.json
      );
    };
    ```
  */
  mkCheck =
    {
      pkgs,
      name,
      scenarios,
      gates ? map (n: {
        name = n;
        scenario = n;
      }) (builtins.attrNames scenarios),
      baseline ? null,
      maxGrowth ? 0.10,
      staleShrinkage ? 0.10,
      absSlack ? 4096,
      gatedMetrics ? gatedMetricsDefault,
      exactMetrics ? exactMetricsDefault,
      nix ? pkgs.nix,
    }:
    let
      mkSubject =
        scenarioName: scenario:
        pkgs.writeText "eval-weight-${name}-${scenarioName}-subject.nix" ''
          import ${scenario.entry} (builtins.fromJSON (builtins.readFile ${
            pkgs.writeText "eval-weight-${name}-${scenarioName}-args.json" (
              builtins.toJSON (scenario.args or { })
            )
          }))
        '';
      resolvedGates = map (
        g:
        {
          maxGrowth = g.maxGrowth or maxGrowth;
          staleShrinkage = g.staleShrinkage or staleShrinkage;
          absSlack = g.absSlack or absSlack;
        }
        // g
      ) gates;
    in
    pkgs.runCommand "eval-weight-${name}"
      {
        nativeBuildInputs = [
          nix
          pkgs.jq
        ];
        scenariosJson = builtins.toJSON (builtins.mapAttrs (n: s: "${mkSubject n s}") scenarios);
        gatesJson = builtins.toJSON resolvedGates;
        baselineJson = if baseline == null then "" else builtins.toJSON baseline;
        gatedJson = builtins.toJSON gatedMetrics;
        exactJson = builtins.toJSON exactMetrics;
        passAsFile = [
          "scenariosJson"
          "gatesJson"
          "baselineJson"
          "gatedJson"
          "exactJson"
        ];
      }
      ''
        export HOME="$TMPDIR"
        # The sandbox's /nix/store is read-only; forcing drvPaths needs a
        # writable store, so relocate physical writes while keeping the
        # virtual store dir (and therefore all hashes) unchanged.
        export NIX_REMOTE="local?root=$TMPDIR/nix-root"
        mkdir -p "$out/scenarios"

        echo "eval-weight [$name]"
        echo "(cpuSeconds/wallMs vary by machine, so they are reported but not gated)"

        for scenario in $(jq -r 'keys[]' "$scenariosJsonPath"); do
          subject=$(jq -r --arg s "$scenario" '.[$s]' "$scenariosJsonPath")
          start_ns=$(date +%s%N)
          NIX_SHOW_STATS=1 NIX_COUNT_CALLS=1 NIX_SHOW_STATS_PATH="$TMPDIR/raw.json" \
            nix-instantiate --eval --strict --quiet --show-trace "$subject" \
            > "$TMPDIR/value.out"
          end_ns=$(date +%s%N)
          wall_ms=$(( (end_ns - start_ns) / 1000000 ))
          jq '${extractJq} + { wallMs: '"$wall_ms"' }' "$TMPDIR/raw.json" \
            > "$out/scenarios/$scenario.json"
          echo
          echo "scenario [$scenario]:"
          jq -r 'to_entries[] | "  \(.key): \(.value)"' "$out/scenarios/$scenario.json"
        done

        gatedFilter=$(jq -c '[.[]] | map({key: ., value: true}) | from_entries' "$gatedJsonPath")
        echo '{}' > "$out/gates.json"
        while IFS= read -r gate; do
          gname=$(jq -r '.name' <<< "$gate")
          gscenario=$(jq -r '.scenario // empty' <<< "$gate")
          if [ -n "$gscenario" ]; then
            value=$(jq --argjson gated "$gatedFilter" \
              'with_entries(select($gated[.key] == true))' \
              "$out/scenarios/$gscenario.json")
          else
            minuend=$(jq -r '.minuend' <<< "$gate")
            subtrahend=$(jq -r '.subtrahend' <<< "$gate")
            value=$(jq --argjson gated "$gatedFilter" -n \
              --slurpfile a "$out/scenarios/$minuend.json" \
              --slurpfile b "$out/scenarios/$subtrahend.json" \
              '$a[0] | with_entries(select($gated[.key] == true))
                     | with_entries(.key as $k | .value = (.value - $b[0][$k]))')
          fi
          jq --arg g "$gname" --argjson v "$value" '.[$g] = $v' "$out/gates.json" \
            > "$TMPDIR/gates.json.tmp"
          mv "$TMPDIR/gates.json.tmp" "$out/gates.json"
        done < <(jq -c '.[]' "$gatesJsonPath")

        echo
        echo "gate values (deterministic; paste-ready baseline):"
        jq . "$out/gates.json"

        if [ ! -s "$baselineJsonPath" ]; then
          echo
          echo "NO BASELINE SET: measure-only mode, check passes."
          echo "Commit the gate values above as the baseline to start gating."
          exit 0
        fi

        fail=0
        stale=0
        while IFS= read -r gate; do
          gname=$(jq -r '.name' <<< "$gate")
          growth=$(jq -r '.maxGrowth' <<< "$gate")
          shrink=$(jq -r '.staleShrinkage' <<< "$gate")
          slack=$(jq -r '.absSlack' <<< "$gate")
          for metric in $(jq -r '.[]' "$gatedJsonPath"); do
            base=$(jq -r --arg g "$gname" --arg m "$metric" \
              '.[$g][$m] // empty' "$baselineJsonPath")
            [ -n "$base" ] || continue
            actual=$(jq -r --arg g "$gname" --arg m "$metric" \
              '.[$g][$m]' "$out/gates.json")
            if jq -e --arg m "$metric" 'index($m) != null' "$exactJsonPath" > /dev/null; then
              ceiling=$base
              floor=$base
            else
              ceiling=$(jq -n --argjson b "$base" --argjson g "$growth" \
                --argjson s "$slack" '(($b * (1 + $g)) | floor) + $s')
              floor=$(jq -n --argjson b "$base" --argjson g "$shrink" \
                --argjson s "$slack" '(($b * (1 - $g)) | floor) - $s')
            fi
            if [ "$actual" -gt "$ceiling" ]; then
              echo "FAIL [$gname] $metric = $actual exceeds ceiling $ceiling (baseline $base)"
              fail=1
            elif [ "$actual" -lt "$floor" ]; then
              echo "note [$gname] $metric = $actual is well below baseline $base; consider tightening"
              stale=1
            fi
          done
        done < <(jq -c '.[]' "$gatesJsonPath")

        if [ "$fail" -ne 0 ]; then
          echo
          echo "Eval weight regressed. If this is intentional, replace the"
          echo "committed baseline with the gate values printed above."
          exit 1
        fi
        [ "$stale" -eq 0 ] || echo "(baseline is loose but within budget; check passes)"
        echo "eval weight within budget"
      '';

  /**
    Builds a shell program that measures the NixOS and home-manager
    configurations of a flake, in staged passes, and reports where the
    evaluation weight goes. The counter columns are deterministic for a
    fixed lock set and Nix version. The CPU and wall clock columns
    compare only between runs on the same machine and store.

    # Inputs

    Takes an attribute set with these attributes:

    `pkgs` (AttrSet; _required_)

    : The package set that the program is built from.

    `name` (String; default `"eval-weight-report"`)

    : The name of the program.

    `nix` (Derivation; default `pkgs.nix`)

    : The Nix that the program runs.

    # Type

    ```
    mkReportApp :: {
      pkgs :: AttrSet;
      name? :: String;
      nix? :: Derivation;
    } -> Derivation
    ```

    # Examples

    ```nix
    apps.eval-weight-report = {
      type = "app";
      program = lib.getExe (
        lib.caisson.eval-weight.mkReportApp { inherit pkgs; }
      );
    };
    ```
  */
  mkReportApp =
    {
      pkgs,
      name ? "eval-weight-report",
      nix ? pkgs.nix,
    }:
    pkgs.writeShellApplication {
      inherit name;
      runtimeInputs = [
        nix
        pkgs.jq
      ];
      text = builtins.readFile ./report.sh;
    };

}
