# Flat engine

The default solver. It runs the same discounted CFR schedule as the recursive
`safe` engine, on the same betting tree, with a different memory layout and
traversal. Code: [FlatSolver.h](../vendor/TexasSolver-console/include/solver/FlatSolver.h)
and [FlatSolver.cpp](../vendor/TexasSolver-console/src/solver/FlatSolver.cpp).

## How it works

The recursive engine visits one decision at a time and scores each leaf
separately. The flat engine handles a whole street at once for each board:

1. Opponent reach flows down every decision of the street.
2. All folds and showdowns are scored together, up to eight at a time.
3. Each next card is solved the same way.
4. Values flow back up. Regrets and averages update in the same pass.

River hands are stored weakest first. A showdown then needs only running totals
of opponent weight, with corrections for the two cards the hand blocks. Leaves
nobody reaches are skipped.

**Threads.** Each job is one betting line and one next card. Results are added
in card order after all jobs finish, so the thread count cannot change a result.

**Storage.** The street being solved uses float32. Later streets use 16-bit
floats, with regrets scaled to the largest value one iteration can produce.
Low memory (`flat,compact-river`) stores future river averages as byte
thresholds. See [river storage](solver-river-storage.md).

**Suit symmetry.** Suits are interchangeable when swapping them leaves the
board, both ranges and every node lock unchanged. The engine solves one card
from each equivalent group and maps its values to the others. `SUI_FLAT` in the
log prints the number of valid suit orders. One means no symmetry.

## Node locks

Locks are read before the storage plan because they can break suit symmetry.
A locked hand always plays its fixed mix. It has no regrets, and its best
response is also held to the mix, so exploitability measures only what the
unlocked hands could gain. Locking every combo of a hand class keeps symmetry.
Locking one combo removes any symmetry that would swap it.

## When the recursive engine runs instead

Trees with more than 12 actions at a decision, uneven showdown payoffs, or CFR
warmup fall back to the recursive engine. The log says so. To choose it
yourself, use `--solver-optimizations safe`.

Checkpoints record the engine, symmetry count and river storage. A checkpoint
from one engine cannot resume in the other.

## Accuracy

Results are not bit-identical to `safe`. The order of additions differs, and
later streets round to 16 bits. Regret matching amplifies tiny differences
when a hand is nearly indifferent. The recursive engine shows the same effect
when its input weights change by one float32 step.

[solver-flat.py](../tests/solver-flat.py) therefore compares every hand after
one iteration, average differences after two, and exploitability after 31. It
covers rivers, turns, flops, locks for both players, symmetric boards, deeper
exports, thread counts, low memory, resume, short deck and the fallback.

## Measurements, December 22, 2026

Apple M5 with 4 performance and 6 efficiency cores. Full solves to the 2%
target with EV export, in process seconds and peak MiB, one run each. Both
engines stopped at the same iteration in every case.

| Fixture | `safe`, 4 threads | `flat`, 8 threads | Low memory, 8 threads | Iterations | Final %, `safe` → `flat` |
| --- | ---: | ---: | ---: | ---: | ---: |
| Wide turn | 2.7 / 91 | 1.2 / 76 | 1.2 / 63 | 51 | 1.957 → 1.996 |
| Tight three-bet flop | 60.2 / 1165 | 17.1 / 597 | 16.7 / 397 | 61 | 1.553 → 1.565 |
| Wide short-stack flop | 45.1 / 1677 | 11.4 / 553 | 11.7 / 376 | 31 | 1.666 → 1.664 |

**Timing limits.** Other programs were using about 3.5 cores and the laptop was
on battery, so eight threads gained little over four. CPU cycles per process
are steadier: 9.2 to 4.3 billion on the turn, 36.2 to 8.5 on the tight flop,
46.1 to 10.1 on the short-stack flop and 52.2 to 15.3 on the wide rainbow flop,
for a few iterations each. The day before, on a quieter machine, a prototype
with matching cycle counts solved the wide rainbow flop in 9.8 seconds against
50.4 for `safe` with four threads.

Suit symmetry only helps when the board and ranges allow it. Of these fixtures,
only the short-stack flop has a valid swap. A two-tone or paired flop with
ordinary ranges has two valid suit orders, and a monotone flop has six.
