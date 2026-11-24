# TexasSolver performance audit

**Start here for the next benchmark:** [Real-solve handoff](real-solve-handoff.md) lists three saved GUI requests, preserved comparison binaries, and replay instructions.

This directory records performance work on the console engine ahead of three-player solving. The first pass covers the current heads-up solver from CLI input to strategy export. All comparisons below use the same game, ranges and iteration count on both binaries.

## Repeated work removed

On a fixed starting board, a hand's compatible opponent weight is the sum of the starting weights of all opposing combos that share no card with that hand or the board. The range manager already computed this value to normalize the initial deal distribution. Every best-response check then scanned both ranges again to reconstruct the same denominator. The CLI runs a check at startup and can repeat it throughout training.

The engine now stores one float per starting combo during the original scan. The scan uses each combo's existing card mask and reads combos by reference. At the root, best response uses the stored denominator in the original multiply-then-divide order. A hand with zero compatible mass contributes zero to the expectation. An entirely incompatible input fails during setup. These weights belong to the starting ranges and board. At a later decision, an opponent's actions have changed the weights. [Range normalization](../src/ranges/PrivateCardsManager.cpp) · [Best-response traversal](../src/solver/BestResponse.cpp)

For ranges of sizes H and K and B diagnostic checks, the pair scanning and root reduction used to cost O((B+1)HK). They now cost O(HK + B(H+K)), with H+K additional floats. On a full-range Hold’em river, each seat has 1,081 combos. Each check formerly performed 2,337,122 pair tests just to reduce the returned hand values to two seat EVs. This change affects the root reduction only. Traversing the tree to obtain those values still costs time.

Inside best-response action traversal, siblings also used to recopy the inactive seat’s reach for every action. The parent now copies the reach matrix once and overwrites only the acting seat’s row per child. With A actions, inactive rows are copied once instead of A times. This preserves separate mutable state for each recursive call.

## Where the tree grows

One player acts at a public decision. A third player introduces additional decisions per betting round, including responses after another player calls or folds. For example, after a bet with raises disabled there can be four ordered fold/call responses from two opponents. The engine can visit these as successive decisions without representing simultaneous joint actions. Private-card combinations are a separate multiplier. On a known river the number of legal, ordered, full-range deals grows from C(47,2) × C(45,2) = 1,070,190 to 966,381,570 with a third seat. Those deals determine blocker-correct payoff weights. Strategy storage still needs only the acting player’s possible hands at each information set.

The board multiplier is distinct again. Starting from a fixed flop, there are at most 49 × 48 = 2,352 ordered public turn/river runouts before private-card filtering. Adding the third player does not increase this count. Turn X, river Y and turn Y, river X may share final-board hand ranks, but the turn betting decisions were made with different information. Keep their betting histories distinct when caching.

| Engine path | Current behavior | Performance implication |
| --- | --- | --- |
| [CLI and runtime](../src/runtime/PokerSolver.cpp) | The CLI supplies two ranges and a known board. The runtime expands classes to weighted exact combos. | Profile with broad and narrow ranges separately. The number of unblocked combos, not the number of range labels, controls private-state work. |
| [Public tree](../src/GameTree.cpp), `buildAction` and `buildChance` | Actions recursively build separate history branches. A chance node has one structural child reused for different cards. | Preserve that distinction. Count action histories by street and board realizations separately. Equal pots or stacks can arise under different observed histories and ranges. Merging their strategy tables would change the game. |
| [CFR traversal](../src/solver/PCfrSolver.cpp), `setTrainable`, `actionUtility`, `chanceUtility` | Persistent regret and average state belongs to the acting seat's hands, actions and deal. The baseline reserves deal slots by street gap. Future cards fan out into separate utility vectors. Packed layouts, blocked-hand compaction and streaming opponent-action results already exist as options. | Estimate dense training bytes as the sum of two scalar arrays × actions × acting hands across reached history/board states. Measure scratch space and rank caches separately. Reuse actor-local state. A joint private-deal table would multiply memory unnecessarily. |
| [River ranks](../src/ranges/RiverRangeManager.cpp) and [payoffs](../src/solver/PCfrSolver.cpp), `showdownUtility` | Board/seat rank lists are sorted and cached. Two monotonic sweeps total weaker and stronger opponent weight with per-card blocker sums. Once sorted, a heads-up showdown costs O(H+K). | Preserve the rank lists when comparing leaf algorithms. A cached rank can be shared across histories with the same board and hand. Payoff totals depend on current reach. Multiplying two independent heads-up win probabilities would count opponents that share a card and mishandle ties. |
| [Reporting](../src/solver/BestResponse.cpp), `actionBestResponse` in policy mode | Optional current-street EV export still scans the opponent range once per hero combo per reported decision. It uses action-conditioned weights and double precision for its mass. | A candidate for a separate benchmark is one node-local total, per-card totals, and exact-combo lookup. For hand xy, compatible mass is total − mass(x) − mass(y) + mass(xy). This reduces work from O(HK) to O(H+K) per node. Verify tiny residual weights and true zeros against the direct sum before adoption. |

## Next performance experiment

Measure the leaf cost independently before changing training or betting rules. Use a known river, three narrow exact ranges, fractional weights, and hands that can tie or collide. Enumerate all legal triples as a reference and compare **per-hand unnormalized utilities and compatible mass**, including two-way and three-way ties. Keep one folded seat's private cards in the deal distribution.

For a candidate faster single-pot showdown, enumerate legal pairs of opponent hands once per leaf. Each pair contributes its product of reaches. Group pairs by strongest eligible opponent rank and number of opponents tied there. Sweep these rank groups in hero rank order. For each group, maintain total pair weight, weight containing each card, and weight containing each two-card subset of the pair’s four cards. For hero xy, the same inclusion-exclusion formula above removes both blockers. A weaker pair awards the whole pot, an equal-rank group awards 1/(1 + tied opponents), and a stronger pair wins the pot. Account for contributions separately to get net utility. This gives a testable path from O(HJK) triple enumeration to O(JK + H) **after ranking**, using rank buckets and streaming sorted hero queries. Count rank-bucket indexing, initialization and memory as well as pair visits. Sparse ranges may favor the simpler reference loop. The candidate has not been benchmarked in the engine.

Benchmark the current heads-up implementation with the CLI command below. For future leaf experiments vary the three range widths independently, and record leaf calls, legal pairs, training time, diagnostic time and peak RSS. Separate a measured change in leaf cost from the number of public histories visited. Existing flop memory measurements and profiling fixtures provide a baseline. [Memory audit](../../../docs/solver-memory.md) · [CLI profiler](../../../scripts/profile-solver.py)

## Reproduction

Save a copy of the unmodified CLI executable with its OpenMP runtime available. Build the updated executable with the same compiler and release configuration. From the repository root, run:

```sh
python3 vendor/TexasSolver-console/multiway/compare-river.py /path/to/before build/solver/console_solver --resources Sui.app/Contents/Resources/solver/resources
python3 tests/solver-memory.py --before /path/to/before --after build/solver/console_solver
python3 tests/solver-root-reach.py build/solver/console_solver
```

The river comparison alternates binary order, checks exported strategies and the printed diagnostic trace, and reports median total wall time and summed best-response phase time. It exercises full ranges, a single bet size, one thread and 51 iterations with a diagnostic every iteration. The five-case regression compares parsed strategy and logged exploitability across river, turn and flop. The root-reach test separately covers a partially blocked range and an impossible deal.

## Results on the development Mac

| Full-range river, median of three runs per binary | Before | After |
| --- | ---: | ---: |
| Sum of best-response phases per run | 262.2 ms | 14.2 ms |
| Entire CLI process, including evaluator startup and JSON export | 4.456 s | 3.838 s |

The benchmark's frequent checks emphasize the changed code. All six runs produced the same strategy and printed exploitability sequence. All five before/after regression fixtures also matched on strategy and logged exploitability. The narrow flop regressions each took longer in their single after run under concurrent load (for example 19.1 s versus 21.0 s on the single-thread fixture). Those runs check correctness. Broad flop throughput and peak memory still need controlled measurements before claiming a gain there.

The [second performance pass](function-profile.md) reports CPU stack samples, function entry counts, and release timings for dictionary loading and CFR traversal.
