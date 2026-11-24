# Handoff · benchmark the actual Sui solves

This guide records how to benchmark elapsed time to the app’s solve target. The first direct comparison and the large unraked run are below. The performance passes are implemented in the working tree. Multiway solving and its broader design are deferred. The remaining question is how much time the changes save on a minutes-long flop with the user’s actual ranges, including previews and action-EV export.

## What we know

| Comparison | Measured result | What the measurement covers |
| --- | --- | --- |
| Pass 1, before vs. after caching compatible opponent weights and reusing inactive reach rows | 262.2 → 14.2 ms in best-response phases; 4.456 → 3.838 s wall | Three runs each, full-range river, diagnostic every iteration. At the root this removes 2.34 million pair checks per full-range river diagnostic. |
| Pass 2, before vs. after decoding each dictionary hand once and borrowing nodes during CFR | 3.412 → 1.043 s wall on the river; 8.083 → 5.039 s wall on a narrow flop | **Entire fresh CLI processes**, including loading and strategy export. River ran 101 fixed iterations. Flop used T9s vs. JTs,43s, 10 BB behind and eight fixed iterations. Both were single-threaded without GUI preview or action-EV export. |
| Training portion of the same pass 2 flop | 3.839 → 3.519 s median | Iteration timings overlap across three runs. Most of the observed end-to-end gain came from startup. Speedup on the user’s long solves is unmeasured. |

The engine and GUI use the same console executable. The GUI normally asks for 2% exploitability, up to 200 iterations, a check interval of 10 and up to four threads. A flop solve trains future streets and exports the current street. In the baseline river profile 90% of main-thread samples were in dictionary construction. The old loader decoded card strings about 52 million times per process. On the narrow flop CFR visited 20.1 million nodes. Of 18.5 million river-rank lookups only 2,452 built a list. After pass 2, showdown evaluation led engine methods by self samples on this flop. Look at allocation, action traversal, showdown scoring and the final policy-EV export in the real flop before picking another optimization.

The [first audit](README.md) includes complexity, memory scaling, and a proposed three-way showdown experiment. The [function profile](function-profile.md) has exact counts, sampling methods and timing dispersion. Both passes matched the previous binary’s reported exploitability and strategies across five fixtures, including isomorphism and four threads. Root blocker tests, optimization flags, checkpoint/resume, and evaluator validation passed. Older multi-GiB tree estimates in the [memory audit](../../../docs/solver-memory.md) are preflight figures for different inputs.

Earlier machine-local investigations are under `docs/local/solver-performance-2026-11-11.md` (allocation counts, initialization, threads and paging) and `docs/local/solver-optimization-experiments.md` (flag-by-flag and time-to-target comparisons). Their binaries and fixtures predate these two passes.

## Real requests ready to replay

These are completed GUI solves found in the local solve library. The historical log’s last `time used` measures elapsed time from the training loop’s timer to just before the final best-response check. It includes earlier periodic checks. Dictionary loading, the initial and final checks, and final export are outside that interval. It is useful for identifying workloads; collect fresh process wall times for the comparison.

| Input directory | Pot / effective stack (BB) | Estimated strategy storage | Historical final check | Historical loop seconds |
| --- | ---: | ---: | ---: | ---: |
| `Qh-9c-3d-3h` | 27.5 / 87 | 10.3 MiB | 51 iterations, 1.4625% | 1.337 |
| `Jc-Th-8s` | 26 / 87.5 | 1,408.8 MiB | 61 iterations, 1.7219% | 90.202 |
| `Qh-9c-3d` | 16.5 / 92.5 | 3,031.4 MiB | 101 iterations, 1.8804% | 588.684 |

The local bundle is at `docs/local/solver-benchmarks/2026-11-22/` in this workspace. It is gitignored. Each `inputs/<board>/` has the exact `input.txt`, setup, manifest, historical log and original library path. All three used baseline flags, a 20 GiB configured strategy-storage budget, previews and EV export. The original packages also contain result JSON. The local `diagnostics/` directory preserves the earlier raw stack samples, function counts and comparative results. `SHA256SUMS` identifies the preserved files.

| Local executable | Use in comparison |
| --- | --- |
| `bin/before-both` | Original engine, before either performance pass |
| `bin/after-pass-1` | Isolate the incremental effect of pass 2 |
| `bin/after-both` | Updated engine, captured from the release build after validation changes |

The three binaries link the Homebrew LLVM OpenMP runtime on this Mac. The working tree contains uncommitted engine changes as well as unrelated work. Preserve these comparison binaries when rebuilding. A clean checkout elsewhere will need the local assets or an equivalent versioned baseline and exported requests.

## Running the comparison

1. Verify checksums. Start with the saved turn as a quick replay check, then run both flops. Use `before-both` and `after-both` for the primary comparison. Add the intermediate binary if attribution matters. Run serially in fresh output directories, alternating order across repeats. A cache hit bypasses training; directly replaying the saved engine input exercises the solver.
2. Keep the captured ranges, board, stack, sizing, raise cap, threads, accuracy target, iteration cap and memory budget identical. Match GUI previews and EV export on both sides. Use the saved input verbatim. The existing `profile-solver.py` fixture generator reconstructs commands from its own presets, and its default 180-second timeout is too short for the longest saved flop.
3. Time from process launch through completed result export. Compare final checked iteration, exploitability, parsed strategies and exported EV/mass fields. Record peak RSS, the logged strategy-storage estimate and any timeout, early stop or memory rejection. A shorter run reaching a different quality or stopping iteration merits separate reporting. For phase attribution, sum the CFR, initial best-response and periodic best-response timers; the residual also includes setup and export.
4. Report per-board medians and run counts. Profile the long flop on a separate run, looking at worker threads as well as the main thread. Keep the profiler overhead out of timing comparisons. Future measurement of full UI latency should also include the app’s result parsing and library write after process exit.

Example for one trial, from the repo root in a macOS shell:

```sh
repo_dir="$PWD"
bundle="$repo_dir/docs/local/solver-benchmarks/2026-11-22"
resources="$repo_dir/Sui.app/Contents/Resources/solver/resources"
(cd "$bundle" && shasum -a 256 -c SHA256SUMS) || exit 1

board=Jc-Th-8s
version=after-both
trial=$(mktemp -d "${TMPDIR:-/tmp}/sui-real-solve.XXXXXX") || exit 1
cp "$bundle/inputs/$board/input.txt" "$trial/input.txt" || exit 1
(
  cd "$trial" || exit 1
  env -u SUI_SOLVER_PARENT_PIPE -u SUI_SOLVER_PARENT_PID -u SUI_SOLVER_STOP_PATH \
    SUI_SOLVER_MEMORY_LIMIT_MB=20480 SUI_SOLVER_PREVIEW_PATH=preview.json \
    SUI_SOLVER_EXPORT_EV=1 /usr/bin/time -l "$bundle/bin/$version" \
    -i input.txt -r "$resources" --optimizations baseline,phases > run.log 2>&1
)
```

This replays the app’s engine workload with diagnostic phase logging on both binaries. The original results, the diagnostic benchmarks and new trial outputs each have a distinct location. The first real-solve comparison is below.

## November 23 real-solve comparison

Replayed a nine-handed NL50 line through Sui’s preflop model. UTG+1 opened to 2.5 BB, SB raised to 12.5 BB, and UTG+1 called. Both runs used J♣ T♥ 8♠, a 26 BB pot, 87.5 BB effective, one-third and 1.5-pot sizes, two re-raises per street, four threads, previews and EV export. The estimated strategy storage was 1,570.3 MiB. The updated release binary ran first, then the original binary before both passes, once each.

| Metric | Original | Updated |
| --- | ---: | ---: |
| CLI wall time through export | 132.84 s | 102.13 s |
| Sum of CFR iteration times | 117.61 s | 90.02 s |
| Sum of best-response times, including the initial check | 11.54 s | 9.73 s |
| Peak RSS reported at phase samples | 1,798 MiB | 1,905 MiB |

Both reached 1.4953449% exploitability at iteration 71. Every exploitability check and the parsed strategy and EV export matched. The updated solve finished 30.71 seconds sooner, a 23.1% reduction for this pair of runs. Timing variation and run-order effects remain unmeasured. The updated timer printed wall time after export, then returned an error while reading an extended system statistic. The original used portable wall timing. RSS figures come from the engine phase logs on both sides.

The exact input, hand setup, generator, logs and verified comparison are in the gitignored `docs/local/solver-benchmarks/2026-11-23/` directory.

## Large unraked benchmark

The saved nine-handed presets reproduced UTG limp, BTN raise to 2.5 BB and
UTG call on 7♣ 8♣ K♥, with a 6.5 BB pot and 97.5 BB effective. The updated
engine finished in 4,235.21 seconds wall time and reached 1.7647084%
exploitability at iteration 101. The old saved solve reached the same check
after 5,000.92 seconds on its training-loop timer, versus 4,164.93 seconds
on the equivalent timer in the updated run. The user stopped the fresh
baseline after 74 seconds, so there is no paired wall-time result for this spot.

Phase logging measured 3,933.51 seconds of CFR and 271.73 seconds of
best-response checks. Peak RSS at sampled phase boundaries was 6.92 GiB.
The large run had no function-level stack samples. Its setup, results and
logs are preserved under `docs/local/solver-benchmarks/2026-11-23-unraked/`.
