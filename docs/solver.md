# Solver engine

Sui bundles a console-only [fork of TexasSolver](../vendor/TexasSolver-console/SUI-FORK.md).
It solves two-player, no-rake postflop trees with discounted CFR.

| Option | Effect |
| --- | --- |
| `flat` | Default. [FlatSolver](../vendor/TexasSolver-console/include/solver/FlatSolver.h) solves a street at a time over contiguous arrays |
| `recursive` | Small float32 [reference engine](../vendor/TexasSolver-console/include/solver/RecursiveSolver.h) for checking `flat`. Several times slower on flops |
| `compact-river` | With `flat`, stores future river averages as bytes. The app's Low memory setting |
| `no-symmetry` | With `flat`, solves suit-equivalent cards separately |

Combine options with commas. `flat` hands trees with more than 12 actions at
one decision to `recursive` and says so in the log.

## Flat engine

For each board of a street:

1. Opponent reach flows down every decision.
2. All folds and showdowns are scored together, up to eight at a time.
3. Each next card is solved the same way.
4. Values flow back up, updating regrets and averages in the same pass.

River hands are stored weakest first, so a showdown needs only running totals of
opponent weight and corrections for the two cards the hand blocks.

**Threads.** A job is one betting line and one next card. Results are added in
card order after all jobs finish, so the thread count cannot change a result.

**Precision.** The street being solved uses float32. Later streets use 16-bit
floats, with regrets scaled to the largest value one iteration can produce.

**Low memory.** A hand with K actions stores K−1 cumulative byte thresholds per
future river decision instead of an average for each action. Training plays from
regrets, so rounding the averages only affects exploitability checks, EVs and
exports. That can change the iteration a solve stops at.

**Suit symmetry.** Two suits are interchangeable when swapping them leaves the
board, both ranges and every lock unchanged. `SUI_FLAT` in the log prints the
number of valid suit orders; one means no symmetry.

## Storage budget

The engine estimates its strategy arrays before allocating them and rejects a
solve above `SUI_SOLVER_MEMORY_LIMIT_MB`. The estimate excludes lookup tables,
scratch and export memory. `--plan-storage 1` prints it without training.

## Node locks

`set_node_locks` takes a JSON array of current-street decisions: the action path,
the ordered actions, exact combos and one fixed mix. Locked hands have no
regrets, and best responses keep to the lock, so exploitability measures only
what unlocked hands could gain. Locking a whole hand class keeps suit symmetry;
locking one combo removes any symmetry that would move it.

## Checkpoints

`--checkpoint FILE`, `--checkpoint-every N` and `--resume FILE` save and restore
full training state. A checkpoint resumes only the same tree, ranges, locks and
engine options. `set_max_iteration` counts the iterations already completed.

## Accuracy and speed

`flat` and `recursive` add in different orders and round differently, and regret
matching amplifies tiny differences for nearly indifferent hands. The
[engine test](../tests/solver-engine.py) therefore compares every hand early on
and exploitability later.

Full solves to 2% on an Apple M5 on December 22, 2026, one run each, in seconds
and peak MiB. The recursive column is the engine `recursive` was reduced from.

| Spot | Recursive, 4 threads | Flat, 8 threads | Low memory, 8 threads |
| --- | ---: | ---: | ---: |
| Wide turn | 2.7 / 91 | 1.2 / 76 | 1.2 / 63 |
| Tight three-bet flop | 60.2 / 1165 | 17.1 / 597 | 16.7 / 397 |
| Wide short-stack flop | 45.1 / 1677 | 11.4 / 553 | 11.7 / 376 |
