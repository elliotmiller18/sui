# Solver optimization options

The bundled engine defaults to `flat`, described in [flat engine](solver-flat.md).
It uses discounted CFR, the requested betting tree and the normal exploitability
check interval. `safe` is the earlier recursive engine at full precision. It is
the reference for tests and the fallback for trees the flat engine cannot hold.
The individual options below tune the recursive engine unless noted.
See [measured results](solver-performance.md) and the earlier
[solver audit](../vendor/TexasSolver-console/multiway/README.md).

## Running an experiment

Build normally with `./scripts/build.sh`.

```sh
# Start Sui with the full-precision reference engine; applies to subsequent GUI solves.
./build/sui view --solver-optimizations safe

# Equivalent environment selection; a CLI selection takes precedence.
SUI_SOLVER_OPTIMIZATIONS=safe ./build/sui

# Direct console engine, with one feature disabled for comparison.
SUI_SOLVER_MEMORY_LIMIT_MB=8192 Sui.app/Contents/Resources/solver/console_solver \
  -i /path/to/input.txt \
  -r Sui.app/Contents/Resources/solver/resources \
  --optimizations safe,no-cache
```

Sui's `solve` and `postflop` commands also accept `--solver-optimizations`. Omitting the option and environment variable selects `flat`. The engine logs `SUI_OPTIMIZATIONS` with the resolved flags. Flags are configured before evaluator/tree construction and remain immutable during threaded solving. They are not commands that can be changed halfway through a solve.

| Preset | Meaning |
| --- | --- |
| `baseline` / `none` | Legacy trainables and hash evaluator with optional switches disabled |
| `flat` | Default. Flat engine with suit symmetry. Future streets use 16-bit state. |
| `flat,compact-river` | `flat` with one byte per independent future-river probability. Sui's Low memory option. |
| `safe` | Recursive engine with packed full-precision training |
| `safe,compact-river` | Full-precision regrets and current-street strategy. [Future river averages](solver-river-storage.md) use one byte per independent probability. |
| `memory` | `safe` plus bfloat16 cumulative average-strategy storage; regret arithmetic remains float32 |
| `all` | `memory` plus bfloat16 regrets and adaptive check scheduling; experimental numerical behavior |

`compact-river`, `recompute-cache` and diagnostic `phases` remain separate opt-ins, even with `all`. Use comma-separated flags or presets. Prefix a flag with `no-` to disable it. A later preset replaces numerical and check-scheduling policies, so `all,safe` restores full precision. `blocked`, either precision flag and checkpointing require packed state and automatically enable `slab`. To compare without packed state, disable its dependents too: `safe,no-blocked,no-slab`.

### Individual options

| Flag | Implementation and boundaries |
| --- | --- |
| `flat` | Selects the flat engine. Needs `cache` and `compact-cache`, and rejects `half-average` and `half-regret`. Falls back to the recursive engine when a decision has more than 12 actions. |
| `symmetry` | Flat engine only. Solves equivalent suits once. `flat,no-symmetry` solves every card. |
| `bulk-ranks` | With `dense`, parses 128 KiB chunks of the existing dictionary using a card lookup table. Validates row boundaries, ranks, duplicate hands and row count. |
| `leaf` | Uses precomputed same-combo indices for folds. With compact caching, reads both card IDs directly from sorted rank records for showdown and best response. Keeps the original summation order for each type of leaf. |
| `dead-leaf` | Returns zeros from a fold or showdown when no opponent hand reaches it, in training and best response. Works with either leaf path. |
| `live-hands` | With `leaf`, drops zero-reach opponent hands before summing. Each leaf counts its live hands first. Folds use the shorter list at half live or less, showdowns at an eighth or less. Other leaves keep the full loop. Reach is never negative, so the skipped terms are all +0 and every rounded sum is unchanged. |
| `kernels` | Specializes packed rows with two to four actions and float32 regrets. Other rows use generic loops. |
| `fused` | With `kernels`, computes expected payoff, regret and average updates together for the updating seat. Locked decisions and warmup use the separate steps. |
| `simd` | Apple Silicon Clang builds process four hands per group on supported packed paths. Preserves double intermediates for positive regret discounts. Scalar fallback covers other targets and trailing hands. |
| `balance` | Assigns outer chance branches to available workers, processes nested deals serially on the owning thread and sums results in deck order. |
| `stack` | The 52-float blocker accumulators in CFR and best response use frame-local fixed arrays. No recursively shared scratch. |
| `scalar` | Terminal and showdown scalar payoff access avoids allocating two-element vector copies. |
| `masks` | Reuses each private hand's cached card mask in terminal paths. |
| `dispatch` | After explicit node-type dispatch, uses static rather than RTTI casts. |
| `coefficients` | Caches iteration-dependent discount coefficients per worker in both legacy and packed trainables, preserving intermediate types. |
| `br-copy` | Borrows chance-result utility arrays when suit permutation is unnecessary. |
| `stream` | Opponent action nodes sum sibling utilities immediately, rather than retaining all sibling results. Player-update nodes retain the action values required for regret updates. |
| `arena` | Leases reach/regret scratch from per-thread bounded pools. Every active recursive frame owns a separate vector. At most 32 idle buffers and 4 MiB idle capacity per worker/type; individual pooled buffers at most 1 MiB. |
| `dense` | Replaces the five-card unordered_map with a 2,598,960-element uint16 table addressed by a combinatorial index. Uses the shared text loader and evaluates five-to-seven-card masks without temporary combination vectors. Short deck uses the same 52-card index with invalid entries marked missing. |
| `cache` | Board-indexed immutable entries, atomic publication and one initialization mutex per entry. A hit never accesses a concurrently mutating unordered_map. Both players and up to two additional public cards have separate slots; final-board ranking caches may share unordered runouts. |
| `compact-cache` | Stores rank, original range index and both card IDs (6 bytes/hand) instead of a 72-byte copied hand record and its two-card allocation. Borrows immutable original hand metadata; that range must outlive all cache accesses and views. |
| `borrow-state` | Borrows a trainable while its action-node traversal frame pins the owner, avoiding a shared state control-block increment per visit. Kept independently switchable because timing benefit is workload-dependent. |
| `canonical-slabs` | With `slab` and existing suit isomorphism enabled, omits state rows that upstream traversal already skips as suit-equivalent. It does not enable isomorphism itself. Requires warmup disabled. |
| `slab` | One pair of contiguous state arrays per action node, with lightweight state views sharing a control block. Legal ordered deal indices map through shared player/street layouts. Removes per-state allocations/control blocks and unused deal slots. |
| `blocked` | Stores only hands compatible with each future board; the map is shared across betting nodes. Public APIs still return full-size strategies with uniform fallback for blocked hands, and export filters blocked combos. Turn/river order stays distinct. |
| `weak-parent` | Uses weak parent references to break game-tree ownership cycles. The baseline retains the strong-parent path for comparison. |
| `lazy-br` | Best response uses a uniform absent-state fallback instead of constructing trainable state merely to inspect its initial strategy. Full-tree training still eventually touches future states. |
| `half-average` | Stores only cumulative average-strategy values as rounded bfloat16. All arithmetic and normalization use float32. |
| `half-regret` | Also stores regrets as bfloat16. Bfloat16 preserves float32's exponent range but has much less precision; this is a numerical experiment, not an exact layout change. |
| `adaptive` | Increases periodic exploitability-check spacing up to 40 iterations while far from target; restores the requested interval near target and checks the last iteration. Can change stopping iteration. |
| `phases` | Prints CFR/best-response/checkpoint duration, peak-RSS counters and action-node state-layout statistics. Diagnostic logging is excluded from ordinary preset timings. |
| `compact-river` | Encodes future river cumulative probabilities in RAM. Requires blocked hands, float32 regrets, float32 earlier streets and disabled warmup. Inspect sizes with `--plan-storage 1` before solving. |
| `recompute-cache` | Rebuilds ranking entries on demand and pins each result through an owning view. Removes retained rank caches while deliberately spending CPU. Takes precedence over indexed caching; not part of a normal preset. |

Best response now propagates only the opponent reach vector in every preset.
The acting player's combo count determines the output size. The root EV still
uses both ranges. All presets share the precomputed same-combo index.
For comparisons to an older release, save its binary before building.

The dense evaluator checks dictionary completeness, duplicate entries, invalid ranks and missing lookup entries. `--validate-evaluator holdem` or `shortdeck` checks every five-card rank against an independent read of the source dictionary and compares 10,000 deterministic seven-card samples.

The state estimate follows the selected packed layout and precision. It remains an estimate of training state, not a process RSS limit: evaluator, ranking caches, layout metadata, allocator overhead, libraries and active scratch also occupy memory. No option silently increases Sui's chosen budget.

## Saving and resuming

```sh
ENGINE=Sui.app/Contents/Resources/solver/console_solver
RESOURCES=Sui.app/Contents/Resources/solver/resources
"$ENGINE" -i input.txt -r "$RESOURCES" --optimizations safe \
  --checkpoint /path/to/checkpoint.bin --checkpoint-every 10
"$ENGINE" -i extended-input.txt -r "$RESOURCES" --optimizations safe \
  --resume /path/to/checkpoint.bin
```

`set_max_iteration` is the total iteration limit, including completed work from the checkpoint. Saving occurs after complete two-player iterations; without `--checkpoint-every`, saving happens at normal completion only. The saved state contains iteration, representation, exact board/ranges/weights, deck, tree topology, actions, payoffs, trainable arrays and initialized-state flags. The DCFR format is versioned; changes to update rules or layout must bump that version. Cache rankings are rebuilt. Only deterministic full-tree training with warmup ≤ 0 is supported.

Each payload has a length and FNV-1a corruption checksum; the manifest and iteration are checksummed too. These are accidental-corruption checks, not cryptographic authentication. Wrong trees/ranges/precision, corrupted/truncated payloads and trailing data are rejected. A temporary file is flushed/fsynced, then renamed over the requested checkpoint. Ordinary write failures remove the temporary file. A forced kill during saving may leave a `.tmp.*` file, but cannot publish a partially written checkpoint. Directory fsync/power-loss durability and concurrent writers are not guaranteed. Keep checkpoint paths private to one solver run.

Checkpointing can write the entire state and is expensive at short intervals. It does not make an oversized state fit after resume. Checkpoint and resume are console options.

## Reproducing the comparisons

```sh
# Serialized runs, temporary solve directories cleaned automatically.
python3 scripts/profile-solver.py --iterations 21 --repeats 3 \
  --configs 'baseline;safe;memory' --output /tmp/sui-comparison.json

# Isolate a proposed improvement.
python3 scripts/profile-solver.py --cases narrow-flop,srp-turn,srp-river \
  --configs 'baseline;safe;safe,no-stack;safe,no-cache'

# Time to Sui's ordinary accuracy target rather than a fixed iteration count.
python3 scripts/profile-solver.py --iterations 200 --accuracy 2 \
  --cases shortstack-flop,srp-turn,threebet-turn,srp-river,threebet-river,exact-turn

# Summarize one comparison report.
python3 scripts/summarize-profile.py /tmp/sui-comparison.json
```

Use `--preview` to write a root frame each iteration and check the stop marker.
Add `--ev` for the extra policy traversal and combo EV export used by the GUI.
With `phases` in each configuration, the JSON includes timings for dictionary
loading, iterations, best responses and optional EV export. `identicalExport`
covers the entire parsed result, including EVs when present. `identicalTrace`
compares logged checks and printed exploitabilities against the first
configuration in that run. Both comparisons are local to one binary.

The driver uses actual bundled NL50 opening, calling and three-betting ranges. It includes rainbow/paired/monotone flops, SRP and three-bet pots, shallow stacks, exact suit-asymmetric turn ranges, multi-size rivers and suit-isomorphic diagnostics. When the three-bet flop reference completes, it also generates a turn input by multiplying exact combo reach through CHECK → smallest BET → CALL, filtering the new card, and normalizing each player's range as Sui does. These fixtures and generation provenance are preserved in the result JSON. `--fixtures prior-results.json --cases conditioned-turn` reuses that exact handoff input.

Weights are a declared flop-heavy workload model, not measurements of the user's usage. Benchmarks run serially with a 3 GiB training-state estimate budget and per-run harness deadline; these limits do not change the app's timeout behavior. Preflight rejection and timeout are results, not successful timing samples. Fresh worker processes report end-to-end wall/CPU time and peak RSS; results include global paging deltas where available, checks, convergence status, binary hash and strategy differences. Global paging deltas include other applications.

Startup matters here: Sui launches a fresh solver for each street. Report startup time and CFR iteration time separately.

`./scripts/test.sh` includes temporary A/B runs, individual switches, one/four-thread execution, exact suit and low-weight ranges, isomorphism, compact river storage, short deck, exhaustive evaluator checks, checkpoint continuation and mismatch/corruption rejection. Reduced precision is checked for finite values. The benchmark tools compare strategy differences, exploitability and time to target.
