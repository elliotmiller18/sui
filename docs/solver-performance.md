# TexasSolver performance study

## Results on Apple Silicon, December 18, 2026

This study covers the recursive `safe` engine, which was the default until
December 22. The [flat engine](solver-flat.md) replaced it.

The largest repeatable CPU
gains came from the specialized packed updates and leaf scoring. Most of the
flop RAM reduction comes from enabling the existing packed representation.
The new implementation used about the same peak memory as the old `safe`
preset on those flops.

The [run ledger](solver-measurements.csv) records 113 trials, including three
budget rejections. Raw reports and stack captures are in the local archive
under `docs/local/performance/2026-12-18/`. The ledger includes binary and
parsed export hashes. Compare hashes only within matching export modes.

### Old and new binaries

Each cell gives process seconds / peak MiB for one run. Every completed
comparison matched the complete parsed export, printed exploitabilities,
logged checks and stopping iteration. CPU speedup uses user plus system time
relative to the old default.

| Fixture | Old default | Old safe | New default | CPU speedup | Iterations | Final % |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Wide rainbow flop | 247.41 / 3376 | 238.12 / 2706 | 71.24 / 2693 | 2.62× | 41 | 1.72233 |
| BTN three-bet flop | 326.93 / 3499 | 286.92 / 2644 | 150.47 / 2648 | 1.82× | 71 | 1.83997 |
| Tight EP1 three-bet flop | 132.07 / 1593 | 106.97 / 1166 | 49.29 / 1166 | 2.48× | 61 | 1.55292 |
| Wide short-stack flop | 84.06 / 2418 | 82.55 / 1679 | 42.54 / 1676 | 2.01× | 31 | 1.66631 |
| Tight turn | 0.86 / 108 | 0.43 / 13 | 0.09 / 13 | 5.98× | 41 | 1.24913 |
| Wide turn | 6.60 / 196 | 5.34 / 89 | 2.73 / 89 | 1.96× | 51 | 1.95720 |
| Wide river | 1.50 / 105 | 0.38 / 11 | 0.17 / 11 | 9.21× | 31 | 0.91112 |
| Conditioned turn | 1.08 / 119 | 1.27 / 22 | 0.65 / 22 | 1.10× | 51 | 1.30053 |

The wide default-depth flop with both sizes failed preflight on all three
configurations. Estimates were 37,020 MiB, 33,786 MiB and 33,786 MiB respectively.
This case would still exceed Sui's initial 8 GiB maximum budget. The
[December 19 storage study](solver-river-storage.md) estimates this tree
with compact river averages and measures accuracy on completed solves.

**Timing limits.** The machine had interruptions during the long runs.
Some engine iteration timers span pauses that Python's monotonic process
timer excludes. The wide rainbow runs were sampled, and early runs also
overlapped compilation or diagnostic checks. The harness switched from
polling to a watchdog during the study, removing up to about 50 ms of
polling delay on short processes. Treat the single-run elapsed times as
observations on this machine. Use CPU time as a cross-check, and use the
repeated within-build comparisons below to isolate changes. Avoid adding
individual phase durations across interruptions.

### Individual changes with preview and policy EVs

Three runs per configuration on the same binary. Values are medians.
The wide turn trained for 51 iterations. Its per-iteration column uses the
median of each run's iteration timings, including preview output.

| Configuration | Wide turn s | Wide turn ms/iteration | Tight turn s | River s |
| --- | ---: | ---: | ---: | ---: |
| New default | 2.707 | 44.49 | 0.180 | 0.136 |
| Static card assignment | 2.892 | 47.93 | 0.224 | 0.116 |
| Scalar hands | 3.093 | 50.69 | 0.223 | 0.106 |
| Separate update steps | 3.150 | 51.51 | 0.233 | 0.102 |
| Generic packed loops | 4.374 | 74.28 | 0.262 | 0.097 |
| Old leaf loops | 3.998 | 65.26 | 0.234 | 0.091 |
| Old dense dictionary reader | 3.197 | 44.49 | 0.674 | 0.407 |
| Rounded averages (`memory`) | 3.255 | 54.46 | 0.181 | 0.094 |
| Legacy layout (`baseline`) | 6.331 | 85.97 | 1.234 | 0.957 |

The switches interact. Generic loops also disable fusion and SIMD.
Disabling fusion still allows vectorized normalization. These time
differences cannot be added. On the wide turn, median dictionary time
fell from 543 ms to 51 ms compared with the old dense reader. The shorter
river has no chance split and only about 26 ms of training. Even switching
off unused card scheduling changed the observed river total by 20 ms.
Small differences here are unreliable. The control ran first each time.

On the wide turn, rounded averages used 73.4 MiB versus 91.5 MiB and
changed an exported action probability by up to 0.71 percentage points.
Every exact variant matched all checks and exported values, including EVs.

### Two-size wide flop with preview and EV export

One additional run per configuration on the short-stack input. All reached
the target after 31 iterations. The exact paths matched strategies, EVs
and checks. The rounded run changed a frequency by up to 0.40 percentage
points. Its smaller footprint came with a longer solve.

| Configuration | Process s | CPU s | Peak MiB | Final % |
| --- | ---: | ---: | ---: | ---: |
| New default | 38.15 | 133.2 | 1676 | 1.666310 |
| Scalar hands | 47.41 | 171.1 | 1678 | 1.666310 |
| Static card assignment | 43.28 | 156.4 | 1677 | 1.666310 |
| Rounded averages | 48.87 | 181.6 | 1269 | 1.666304 |
| Legacy layout | 84.61 | 291.6 | 2438 | 1.666310 |

### Skipping absent opponent hands, December 21, 2026

After some training, 59–74% of the opponent hands visited at CFR leaves had
zero reach, and 3–19% of leaves had no opponent hand at all. `dead-leaf`
returns immediately from those leaves. `live-hands` shortens the opponent list
elsewhere. Both are in `safe`. Median CPU cycles for the whole process, four
workers, relative to `safe,no-dead-leaf,no-live-hands` in the same binary:

| Fixture | Iterations | Runs each | `dead-leaf` | Both |
| --- | ---: | ---: | ---: | ---: |
| srp-turn | 41 | 4 | −3% | −12% |
| tight-flop | 5 | 3 | −16% | −18% |
| shortstack-flop | 3 | 2 | −15% | −19% |

Cycles replace elapsed time here because other programs were using the
machine. The counts include startup and the first best response, where few
hands are absent. The flops stopped after a few iterations, so these are not
time-to-target results. Exports and printed exploitabilities were identical.

Using the shorter list at every leaf was rejected. It slowed showdowns, where
rank comparisons cost more than the additions saved, and slowed the first best
response, where most hands are live. A synthetic leaf benchmark set the cutoffs.
On folds with 70% of hands absent, the shorter list took about half the time.

## What was measured

Each comparison uses a fresh release process, four requested threads, bundled
NL50 ranges, a 2% exploitability target, a maximum of 200 iterations and the
ordinary check interval of 10. The engine checks after iterations 11, 21,
31 and so on. Previews and stop polling are on. The run includes the initial
best response, training, periodic checks and the current street export. The
repeated switch comparisons also include policy EV export. Sui's UI, cache
lookup and child-process launch from Swift are outside these measurements.

The two stored versions are the working tree at the start of the study,
including node locking, and the optimized engine. The starting version
defaulted to `baseline` with separate state allocations and a hash evaluator.
Its existing `safe` preset already offered exact packed state and dense ranks.
Compare to both when attributing memory gains. The new `baseline` switch
retains legacy state and evaluator choices while sharing some infrastructure
with `safe`.

## Workloads

| Fixture | In position vs out of position | Board | Pot / remaining BB | Bet sizes, re-raises |
| --- | --- | --- | --- | --- |
| srp-rainbow | BTN open vs BB call | Th 7c 6d | 5.5 / 97.5 | 33⅓%, one |
| default-deep-flop | BTN open vs BB call | Th 7c 6d | 5.5 / 97.5 | 33⅓% and 150%, two |
| shortstack-flop | BTN open vs BB call | Js Ts 2d | 12 / 20 | 33⅓% and 150%, two |
| threebet-flop | BTN calls SB three-bet | Kh 9c 4d | 21.5 / 90 | 33⅓% and 150%, two |
| tight-flop | EP1 calls SB three-bet | Kh 9c 4d | 21.5 / 90 | 33⅓% and 150%, two |
| tight-turn | EP1 calls SB three-bet | Kh 9c 4d Ac | 45 / 78 | 33⅓% and 150%, two |
| srp-turn | BTN open vs BB call | Th 7c 6d 2h | 12 / 94 | 33⅓% and 150%, two |
| srp-river | BTN open vs BB call | Th 7c 6d 2h As | 26 / 87 | 33⅓% and 150%, two |
| conditioned-turn | Exact reach from threebet-flop | Kh 9c 4d 2c | After check, small bet, call | 33⅓% and 150%, two |

The harness uses a 6 GiB limit on estimated strategy storage. Process peak
RSS includes additional data and can exceed the estimate. The deep wide
case and its single-size counterpart are separate inputs. No hand is
automatically simplified after a memory rejection.

## Where time went

macOS `sample` on the wide single-size flop, at a 2 ms sampling interval,
identified the following self samples. The first capture ran for six seconds
and the second for seven seconds. Compare ranks within each column only.

| Routine | Old baseline | Old safe |
| --- | ---: | ---: |
| CFR showdown | 2,034 | 2,943 |
| Current strategy | 1,731 | 1,404 |
| Regret update | 1,513 | 1,630 |
| CFR fold payoff | 1,158 | 1,303 |
| Same-hand lookup | 355 | 473 |
| Action traversal | 488 | 517 |

The six-second follow-up sample on the optimized wide flop put compact
showdown first (3,656), then folds (1,628), fused updates (721) and strategy
generation (569). The next CPU experiment should focus on repeated ranking
sweeps with different action reaches. Replacing the reverse loss sum with
total minus wins and ties would change floating-point rounding.

A compiler vectorization diagnostic on the packed loops found that indirect
hand indices prevented vectorization of the fused update. The ARM64 Clang
path uses explicit four-hand arithmetic and scalar gathers and scatters.
Each lane belongs to one hand. Action order, positive-regret double
multiplication, scalar tails and the two separate showdown sweeps are retained.
No fast-math flags, sampling, coarser stopping checks or new suit symmetry
assumptions enter the default.

## Design choices

- Store only legal hands in packed state and keep each turn/river order
  distinct. The strategy payload is still eight bytes per legal hand per
  action. Memory cost grows with all future decisions, even when exporting
  only the current street.
- Move same-hand fold corrections to range construction. Store both card IDs,
  rank and reach index in six bytes per sorted hand. This avoids loading
  separate private-card records during both showdown sweeps.
- Keep the best-response fold sum in its original rank order. CFR sums folds
  in range order. Replacing one with the other would change rounding.
- Propagate only opponent reach through best response. Root normalization,
  policy EVs and constrained decisions still use their original probabilities.
- Fuse payoff, regret and average updates on common packed nodes. Lock-bearing
  nodes take the regular route so their overrides apply before aggregation.
  Uncommon action counts keep the generic implementation.
- Let each worker take another outer card as it finishes. Results are added
  in deck order. No two workers own the same state row.
- Parse the existing dictionary in bounded chunks on each fresh launch.
  This avoids maintaining another on-disk format or invalidating a derived
  lookup file when the source dictionary changes.
- Keep reduced precision, rank recomputation and adaptive
  checks opt-in. The first and last can change returned strategies. The
  ranking option trades RAM for CPU work. The
  [option guide](solver-optimization-experiments.md) describes their limits.

## Regression checks

The bundled release passed the solver optimization, packaging, node lock,
root reach, preview and cooperative stop, CLI smoke, solve cache, budget
and parent lifetime tests. The wide-turn regression compares full exported
policies and EVs with each optional fast path switched off. It also compares
three-iteration checkpoint files byte for byte, including hidden river
strategies and initialization flags. The evaluator test exhaustively checks
both five-card dictionaries plus 10,000 sampled seven-card hands per deck.

## Reproduction

Save a release binary before rebuilding. Use the CMake output in
`build/solver/console_solver` on the same Mac so it can find Homebrew OpenMP.
The app copy instead needs its adjacent bundled OpenMP library.

```sh
python3 scripts/profile-solver.py --binary build/solver-before \
  --cases srp-rainbow,threebet-flop,tight-flop,tight-turn,shortstack-flop,srp-turn,srp-river,default-deep-flop \
  --preview --iterations 200 --accuracy 2 --timeout 2400 --budget 6 \
  --configs 'baseline,phases;safe,phases' --output build/before.json
python3 scripts/profile-solver.py --fixtures build/before.json \
  --preview --iterations 200 --accuracy 2 --timeout 2400 --budget 6 \
  --configs safe,phases --output build/after.json
python3 scripts/profile-solver.py --preview --ev --iterations 200 --accuracy 2 \
  --timeout 2400 --budget 6 --repeats 3 --cases srp-turn,tight-turn,srp-river \
  --configs 'safe,phases;safe,no-balance,phases;safe,no-simd,phases;safe,no-fused,phases;safe,no-kernels,phases;safe,no-leaf,phases;safe,no-bulk-ranks,phases;memory,phases;baseline,phases' \
  --output build/switches.json
python3 scripts/profile-solver.py --cases shortstack-flop --preview --ev \
  --iterations 200 --accuracy 2 --budget 6 --timeout 1800 \
  --configs 'safe,phases;safe,no-simd,phases;safe,no-balance,phases;memory,phases;baseline,phases' \
  --output build/flop-switches.json
python3 scripts/summarize-profile.py build/after.json --reference build/before.json
python3 scripts/summarize-profile.py build/switches.json
```

Reuse the first report as the fixture source for the second binary to
hold the action-conditioned turn constant. For each completed case compare
`strategySHA256`, printed exploitabilities and every check's iteration and
exploitability. Elapsed timestamps are expected to differ. The checksum
covers the complete parsed JSON with sorted keys. Results with a nonzero
exit code or a timeout are excluded from speed comparisons.
