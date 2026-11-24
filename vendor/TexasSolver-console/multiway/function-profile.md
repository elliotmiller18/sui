# Second pass · evaluator startup and CFR traversal

Each Sui CLI solve loads a five-card rank dictionary, builds the tree, trains, and exports the strategy. A short river solve spends much of its time before the first training iteration. A flop solve also traverses the same public tree millions of times. We measured these separately on the heads-up engine after the root reach optimization.

## Baseline profile

Two existing fixtures from [profile-solver.py](../../../scripts/profile-solver.py) ran with the release compiler settings, default optimization toggles, one thread, zero accuracy cutoff and current-street export. The narrow flop ran eight iterations and the single-raised-pot river ran 101. These choices give both fixtures enough traversal to inspect without treating a wide flop as a desktop-sized benchmark.

macOS `sample` collected main-thread stacks every 2 ms from process launch. Of 2,174 river samples, 1,950 (90%) were under dictionary construction. On the flop that was 2,361 of 5,160 (46%). The main training loop’s CFR call accounted for another 2,351 flop samples (46%). Within the flop profile, action utility and showdown utility were the top solver traversal functions by self samples (249 and 201). Allocator free was the most frequent top-of-stack frame overall (495). Inclusive samples include callees, so they must not be added to self samples.

A separate Clang-instrumented build counted function entries. Timing comes from the ordinary release binaries. The table lists selected engine functions with high call counts, excluding standard-library routines.

| Function | Narrow flop | Single-raised-pot river |
| --- | ---: | ---: |
| Card::strCard2int | 51,981,159 | 52,011,269 |
| Card::boardInts2long | 36,700,086 | 6,863,294 |
| PCfrSolver::cfr | 20,060,928 | 10,302 |
| RiverRangeManager::getRiverCombos (board mask) | 18,459,728 | 8,320 |
| PCfrSolver::showdownUtility | 7,639,296 | 3,434 |
| PCfrSolver::actionUtility | 7,282,048 | 3,636 |
| PCfrSolver::terminalUtility | 5,085,248 | 3,232 |

The flop had only 2,452 river rank-list builds. Most of those 18.5 million requests found cached ranks. Rank-list lookup and scoring a new board deserve separate counters in a multiway benchmark.

## Changes

* **Dictionary loading.** Each of the 2,598,960 rows used to build a five-card mask twice. Each mask conversion decoded the five card strings once in a constructor and again when extracting their IDs. The loader now decodes the five tokens once and inserts the mask and rank together. The hash table reserves space for the known number of rows. This removes 38,984,400 card-string conversions per fresh Hold’em process. The dense and hash layouts use the same row reader. [Dic5Compairer.cpp](../src/compairer/Dic5Compairer.cpp)
* **Training.** The tree already owns the children for the full recursive traversal. CFR now takes references to nodes, including when dispatching to action, terminal, showdown and chance handlers. A chance handler retains its structural child once for all card outcomes, and action aggregation reuses the acting seat index across hands. The same traversal still visits every legal branch. [PCfrSolver.cpp](../src/solver/PCfrSolver.cpp)

## Reproducing the profile

Generate the exact inputs in a scratch directory. Run this Python snippet from the repository root:

```python
import runpy
from pathlib import Path

profiler = runpy.run_path("scripts/profile-solver.py")
for name, iterations in [("narrow-flop", 8), ("srp-river", 101)]:
    fixture = next(c for c in profiler["cases"]() if c["name"] == name)
    Path("/tmp", name + ".input").write_text(profiler["script"](fixture, iterations, 0, 1))
```

Use a separate working directory per process for the CLI’s log and result files. With absolute paths to the binary and expanded evaluator resources in `SOLVER` and `RESOURCES`, collect a stack sample on macOS:

```sh
"$SOLVER" -i /tmp/narrow-flop.input -r "$RESOURCES" --optimizations phases > run.log &
pid=$!
sample "$pid" 60 2 -mayDie -file stacks.txt
wait "$pid"
```

For counts, compile and link a separate release build with Clang’s `-fprofile-instr-generate`. This pass instrumented Card, Dic5Compairer, PCfrSolver, BestResponse, DiscountedCfrTrainable and RiverRangeManager. Run the same input with `LLVM_PROFILE_FILE=counts.profraw`, then use `xcrun llvm-profdata merge counts.profraw -o counts.profdata` and `xcrun llvm-profdata show --all-functions --counts counts.profdata`. Use the **Function count** field for each method. The sampling report’s frame counts measure time on the stack rather than calls.

## Release results

| Median of three runs per binary | Before | After |
| --- | ---: | ---: |
| River, full CLI process | 3.412 s | 1.043 s |
| River, CFR iterations only | 0.041 s | 0.034 s |
| Narrow flop, full CLI process | 8.083 s | 5.039 s |
| Narrow flop, CFR iterations only | 3.839 s | 3.519 s |

The benchmark alternated binary order within each fixture. Every run used the same CLI input and compared parsed strategy output and the full printed exploitability trace. Total runtime includes table loading and export. CFR times sum the engine’s iteration timers. Flop CFR measurements ranged from 3.53–4.02 s before and 3.28–4.55 s after. Those ranges overlap substantially. The clearest gain is the reduction in total process time for a fresh solve. A workload that keeps one evaluator alive across solves would amortize that startup cost.

A second sample of the updated narrow flop found the most self samples among engine methods in `showdownUtility` (239), `actionUtility` (183) and `getcurrentStrategyNoCache` (133). The allocator’s free routine was the leading individual frame (274). The updated river spent the most self samples inserting ranks in the hash table (84). These are rankings within each sampled run. Startup samples can be missed when attaching to a short process.

The packaged binary matched the prior binary’s full exported strategies and logged exploitability checks on the five river/turn/flop regression fixtures, including suit isomorphism and four threads. The evaluator validator separately parses the source dictionary and checks every five-card rank against both table layouts, plus 10,000 seven-card hands per deck.

For the next traversal experiment, the flop profile makes showdown a better target than rebuilding the rank dictionary again. There were two sorted rank-list requests per showdown evaluation, for millions of evaluations against the same boards. Measure the cost of scoring already-ranked hands separately from the first rank-list build, with real action-conditioned reaches.
