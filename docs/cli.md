# Command-line reference

```sh
# Preflop click-through from UTG:
./build/sui view

# Catalog and export (JSON; bundled default library):
./build/sui list --position UTG
# Use an exact spot ID from list with export --position UTG --spot ID

# Explicit chart preview, rather than a click-through session:
./build/sui view --position UTG

# Compute a real postflop tree, then open its clickable UI:
./build/sui postflop --board Qs,8d,7h,2c --pot 4 --stack 10 \
  --ip-range T9s --oop-range JTs,43s --out /tmp/my-new-postflop

# Low-level runner for arbitrary TexasSolver input files:
./build/sui solve --solver-home /path/to/TexasSolver \
  --input /path/to/commands.txt --out /tmp/my-new-solve --timeout 120
```

`postflop` also accepts `--solver-home` and `--timeout`. The default has no
time limit. `view`, `solve`, and `postflop` accept
[`--solver-optimizations`](solver-optimization-experiments.md). `list` produces exact spot IDs and source paths; `export` requires an exact `--spot` when more than one matches. JSON vectors follow the returned action order. Invalid ranges, duplicate hands, conflicting frequencies and reused output directories are rejected. Small chart export rounding (up to 0.2 percentage points above 100%) is normalized.

The runner uses `console_solver -i input.txt -r resources` in a fresh output directory. It checks process completion and strategy JSON; it never substitutes estimated strategy. macOS approval of the GUI does not necessarily approve the separate `console_solver` executable. Builds are currently local and not notarized.


See [the usage guide](usage.md) for the native app and [the architecture](architecture.md) for solver integration.
