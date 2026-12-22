# Compact river averages

For a large flop or turn, check **Low memory** beside **RAM budget (GiB)**.
To launch Sui with the option already checked, run

```sh
./build/sui view --solver-optimizations flat,compact-river
```

The default is `flat`. This page describes and measures the earlier recursive
engine, `safe`, which uses float32 throughout. The [flat engine](solver-flat.md)
keeps the same byte averages for future rivers and stores other future-street
state in 16 bits. Both modes use RAM for training. The solver has
no disk overflow or file-mapped training mode. Explicit console checkpoints
still write snapshots on request. macOS may swap memory under pressure.

## What can wait until a card is selected?

Sui already saves the current street and solves the next street when the
user selects a card. After each action, it multiplies each combo's reach
weight by the probability of that action. It removes hands blocked by the
new card and passes the two conditioned ranges, remaining stack, pot and
board to the next solve. When the river is selected, that solve has no
future rivers, so the entire river solve uses float32 state.

During flop training the solver needs a value for every turn continuation,
and each turn value depends on river play. The final turn ranges alone
cannot reproduce the river regrets accumulated against the changing
opponent strategy over the training history. Replaying that history would
require earlier reach vectors and repeated traversals.

Instead, keep all regrets, flop averages and turn averages in float32.
Compress only the **future river averages** used for exploitability checks,
policy EV and deeper console exports. The current strategy used in training
comes from regrets. At a fixed iteration, rounding the averages leaves those
regret updates unchanged. A different exploitability estimate can still
change the stopping iteration and therefore the strategy returned.

## Layout

For a legal hand with K actions, store K float32 regrets and K−1 byte
thresholds for the cumulative action distribution. The last threshold is
always 255. Adjacent differences divided by 255 reconstruct the normalized
probabilities on demand. Two actions take 9 bytes instead of 16. Three take
14 instead of 24. Four take 19 instead of 32.

Every row adds the same total weight per update. Recompute the running
mass once per worker and iteration from the discount and averaging schedule.
Blend the new distribution with the stored thresholds using the new
weight's fraction of that mass. All thresholds of a given hand use the
same deterministic rounding offset, varying by deal, hand and iteration.
This keeps thresholds ordered and allows small probabilities to move
between byte levels. The four-hand Apple Silicon path and generic path use
the same representation. Checkpoints identify the layout and reconstruct
the scalar on resume. Warmup must be disabled.

## Planning

Use a normal console script containing `start_solve`. Planning ends before
allocating training arrays. The engine prints the RAM estimate and bytes
saved. For a preflight against a specific budget, also set
`SUI_SOLVER_MEMORY_LIMIT_MB` to the desired number of MiB.

```sh
engine=Sui.app/Contents/Resources/solver
"$engine/console_solver" -i /path/to/input.txt -r "$engine/resources" \
  --optimizations safe,compact-river --plan-storage 1
```

December 19, 2026 estimates in decimal GB for Th 7c 6d, pot 5.5, stack
97.5, 33⅓% and 150% sizes on all streets, raise limit 3, no isomorphism.
Only ranges vary between rows. These are **strategy storage estimates**.
The ranking cache, tree, scratch memory, allocator and export also use RAM.

| Ranges | Full precision | Compact |
| --- | ---: | ---: |
| BTN open / BB call | 35.43 | 20.55 |
| SB open / BB call | 40.86 | 23.70 |
| All legal combos | 90.71 | 52.56 |

The first tree has 1,952 decision nodes. River decisions account for 99.7%
of its original storage. Removing every per-deal view and initialization
flag would save about 0.10 GB. Compressing the averages saves 14.87 GB.

All 16 standard benchmark fixtures pass preflight at 20 GiB in compact
mode. The default-depth BTN tree still exceeds Sui's initial 8 GiB budget.
The app retains its existing limit and retry behavior. A 24 GB machine
also needs room for the OS and other programs. The largest trees were
planned only to avoid forcing OS swap on the test machine.

## Measured solves

Apple Silicon, four workers, 4 GiB budget, 200-iteration limit, 2% target,
standard checks, live previews and policy EVs. Each cell gives process
seconds / peak MiB. All five pairs reached the target at the same iteration
and had identical current-street action probabilities. The last column is
the largest absolute EV change across exported hands and decisions in BB.

| Fixture | Full precision | Compact | Iterations | Exploitability %, full → compact | Max EV change |
| --- | ---: | ---: | ---: | ---: | ---: |
| Wide rainbow flop, 100 BB | 38.63 / 2,700 | 43.23 / 1,569 | 41 | 1.72233 → 1.72335 | 0.000421 |
| Tight EP1 three-bet flop | 32.79 / 1,166 | 33.70 / 691 | 61 | 1.55292 → 1.56122 | 0.001564 |
| Wide short-stack flop | 27.12 / 1,678 | 27.89 / 987 | 31 | 1.66631 → 1.66645 | 0.000166 |
| Wide turn | 1.58 / 91 | 1.59 / 61 | 51 | 1.95720 → 1.95917 | 0.017735 |
| Wide river | 0.07 / 13 | 0.07 / 13 | 31 | 0.91112 → 0.91112 | 0 |

The wide rainbow timing fixture uses one size and raise limit 2. The
two-size, raise-limit-3 tree above is much larger. The largest measured
EV difference was on the turn. The standalone river matched the complete
export and check history. The system-wide swap-out counter did not increase
during these runs. This observation depends on other applications and
available RAM.

An earlier scalar implementation of the compression step added 15.2%
and 14.5% wall time on the tight and short-stack flops. With four-hand
vectorization the overhead was 2.8% on each and 11.9% on the wide rainbow
flop. Each implementation had one run per configuration. Control times
varied across builds, so compare paired results and treat timings as
indicative. The local archive contains both reports under
`docs/local/performance/2026-12-19/ram1.json` and `ram2.json`.

```sh
python3 scripts/profile-solver.py --binary build/solver/console_solver \
  --configs 'safe,phases;safe,compact-river,phases' \
  --cases srp-rainbow,tight-flop,shortstack-flop,srp-turn,srp-river \
  --iterations 200 --accuracy 2 --timeout 900 --preview --ev --budget 4 \
  --output build/river-profile.json
python3 scripts/summarize-profile.py build/river-profile.json
python3 tests/solver-river-storage.py
```
