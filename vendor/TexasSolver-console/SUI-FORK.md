# Sui solver fork

A modified version of TexasSolver's console branch, under the original
[AGPL-3.0 license](LICENSE).

- Upstream: https://github.com/bupticybee/TexasSolver/tree/6dfb65b4d7ed081da509e8d8c3d82138c4708267
- Branch archive downloaded 2026-10-22, SHA-256 `1f32c46aea34de39c49c4c6a9805ab0c0dc80a3f6e68f9a3e0a66a4874efc5d5`

Modified October to December 2026. The console commands, betting tree rules,
discounted CFR schedule, lookup tables and JSON export shape come from upstream.
The solver itself was rewritten.

## Changes

- Two engines replace upstream's: `flat` and the smaller `recursive`. The
  [engine guide](../../docs/solver.md) describes them.
- Bets keep fractional chip amounts. Raises are sized from the pot after calling,
  respect the minimum raise and cap at the stack; duplicate sizes are merged.
- Positive range weights are never discarded, however small.
- Node locks, a storage budget, checkpoints, live frames and early stopping.
- Errors exit with a message and status 1 instead of aborting.
- The GUI, Python bindings, unused solvers, sample data and the fmt dependency are gone.

## Added console commands

| Command | Meaning |
| --- | --- |
| `set_raise_limit N` | 0–4 wagers per street. The opening bet counts as one, so the app sends its re-raise limit plus one |
| `set_node_locks JSON` | Fixed mixes for current-street decisions |
| `describe_street FILE` | Write the current street's betting tree without solving |

`set_use_isomorphism` is accepted and ignored; `flat` detects suit symmetry itself.

## Environment

| Variable | Meaning |
| --- | --- |
| `SUI_SOLVER_OPTIMIZATIONS` | Engine options when `--optimizations` is absent |
| `SUI_SOLVER_MEMORY_LIMIT_MB` | Strategy storage budget |
| `SUI_SOLVER_EXPORT_EV=1` | Export each player's hand values at every first-street decision |
| `SUI_SOLVER_PREVIEW_STDOUT=1` | Print the root strategy after every iteration as a `SUI_PREVIEW:` line |
| `SUI_SOLVER_STOP_PATH` | Finish the current iteration and export once this file exists |
| `SUI_SOLVER_PARENT_PIPE=1`, `SUI_SOLVER_PARENT_PID` | Exit when the launching app dies and its end of stdin closes |
