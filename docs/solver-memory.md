# Solver memory audit

Historical measurements from 2026-11-03. This audit examined the vendored console engine and the actual
Th/7c/6d, pot 6.5 BB, remaining stack 97.5 BB request. The memory-only comparison kept the betting tree, ranges, float precision,
raise limit and solve target unchanged. Those historical measurements used
engine raise_limit=4 (the opening bet plus up to three raises). The app now
separately exposes a 0–2 raise limit and
defaults to two, so new app solves use a smaller tree than that comparison.

## Changes implemented

Every discounted-CFR training state formerly owned two action-by-hand float
arrays (`r_plus`, `cum_r_plus`) and one hand-sized float array (`r_plus_sum`).
The last array is just the sum of positive regrets for that hand. It is now
computed in a scalar at its point of use, preserving the original sequence of
float additions for each hand. Updates also use a scalar rather than allocating
replacement scratch arrays. Persistent array storage falls from `(2A + 1)H`
floats to `2AH`, where A is action count and H is hand count. The per-state
vector header is also removed. The RAM estimator reflects the new layout.

`RiverCombs` formerly stored an unused board vector for every cached hand.
The board already identifies the cache entry in `RiverRangeManager`. Removing
that field and its constructor argument avoids a vector header and a separate
board allocation per cached hand. Hand ranks, sorting and reach indices stay
the same.

## Measurements

The old binary was saved before the change. Before/after engine runs used the
same input, 21 fixed iterations, 0 accuracy cutoff and current-street export.
Parsed exported strategy JSON and every logged exploitability reading were
identical for all five fixtures. Timings were observed under concurrent system
load; these are memory checks, not claims of faster solving.

| Fixture | Peak resident RAM before | After | Strategy-array estimate before / after |
| --- | ---: | ---: | ---: |
| River, mixed ranges | 133.23 MiB | 133.38 MiB | <0.1 / <0.1 MiB |
| Turn, exact combos including 0.0001 weight | 134.12 MiB | 134.03 MiB | 0.6 / 0.5 MiB |
| Flop, one thread | 259.70 MiB | 241.56 MiB | 115.0 / 93.9 MiB |
| Flop, suit isomorphism enabled | 212.47 MiB | 201.45 MiB | 115.0 / 93.9 MiB |
| Flop, four threads | 260.88 MiB | 243.00 MiB | 115.0 / 93.9 MiB |

For the user's large flop request, preflight alone reports **19,497.0 MiB →
16,348.3 MiB**, or **19.04 GiB → 15.97 GiB**: about **16.1% less estimated
training-state RAM**. This is not a measurement of that full solve's peak RSS
or convergence time; the large tree was deliberately rejected before training.
The small fixtures' total RSS improves less because hand-evaluator tables,
runtime libraries and other allocations contribute a relatively fixed cost.
The RAM budget is an estimate check, not an allocator-enforced process limit.

After adding the Re-raises / street picker, a separate preflight-only check of
the later Th/7c/6c request measured 20,076.3 MiB at raw engine limit 4 versus
16,176.6 MiB at raw limit 3. The latter corresponds to the new UI default of
two raises after the opening bet: about 19.61 → 15.80 GiB. This input has
different ranges/board from the earlier Th/7c/6d memory-layout comparison.

Reproduce against a baseline binary saved beside its OpenMP library:

```sh
python3 tests/solver-memory.py --before /path/to/baseline/console_solver
# Optional: estimate an existing large request without training it
python3 tests/solver-memory.py --before /path/to/baseline/console_solver \
  --preflight-input /path/to/input.txt
```

The comparison uses a fresh child process for each peak-RSS measurement and
cleans its temporary binaries' output/log directories. It does not ship the
baseline binary. `scripts/test.sh` remains the regular regression suite.

## Current memory options

The app checks estimated strategy storage against the selected budget before
training. This estimate covers the regret and average-strategy arrays.
The evaluator, river-rank cache, temporary buffers and allocator overhead
also use memory. Peak resident memory is a separate runtime measurement.

The console's [optimization switches](solver-optimization-experiments.md)
include dense rank lookup, compact cached hands, packed strategy arrays and
board-blocked hand compaction. The `safe` preset retains float32 strategy
storage. `memory` compresses cumulative average-strategy storage and `all`
also compresses regrets and changes check scheduling. Smaller betting trees
change the available actions and should be compared separately from changes
to the storage layout.

The GUI disables suit isomorphism. The console can use it with suitable input
ranges and disables it when either range contains exact combos.

## Checkpoints and mapped storage

The console supports checkpoint/resume for deterministic packed-state runs.
A checkpoint includes complete training state at an iteration boundary.
Exported strategy JSON contains the normalized strategy for study.

The separate `mapped` experiment stores packed arrays in temporary file
mappings. macOS can page those arrays to disk. It does not enforce a resident
memory limit. A bounded-RAM solver would require explicit eviction and a
traversal schedule that limits repeated SSD traffic. See the
[optimization guide](solver-optimization-experiments.md) for commands and
format limitations.
