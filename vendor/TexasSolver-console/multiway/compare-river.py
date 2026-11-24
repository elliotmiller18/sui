#!/usr/bin/env python3
"""Compare CLI wall time and results on a broad river range with frequent BR checks."""
import argparse
import json
import re
import statistics
import subprocess
import tempfile
import time
from pathlib import Path

def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("before", type=Path)
    parser.add_argument("after", type=Path)
    parser.add_argument("--resources", required=True, type=Path)
    parser.add_argument("--repeats", default=3, type=int)
    args = parser.parse_args()
    if args.repeats < 1:
        parser.error("--repeats must be positive")

    ranks = "23456789TJQKA"
    hands = [r + r for r in ranks]
    hands.extend(hi + lo + suit for i, hi in enumerate(ranks)
                 for lo in ranks[:i] for suit in ("s", "o"))
    full_range = ",".join(hands)
    request = f"""set_pot 10
set_effective_stack 20
set_board Qs,8d,7h,2c,3s
set_range_ip {full_range}
set_range_oop {full_range}
set_bet_sizes ip,river,bet,50
set_bet_sizes oop,river,bet,50
set_raise_limit 1
build_tree
set_thread_num 1
set_accuracy 0
set_max_iteration 51
set_print_interval 1
start_solve
set_dump_rounds 1
dump_result result.json
"""
    binaries = [args.before.resolve(), args.after.resolve()]
    times = [[], []]
    br_times = [[], []]
    expected = None
    with tempfile.TemporaryDirectory(prefix="sui-river-") as directory:
        work = Path(directory)
        (work / "input.txt").write_text(request)
        for repeat in range(args.repeats):
            for index in (range(2) if repeat % 2 == 0 else reversed(range(2))):
                output = work / "result.json"
                output.unlink(missing_ok=True)
                start = time.perf_counter()
                result = subprocess.run(
                    [str(binaries[index]), "-i", "input.txt", "-r", str(args.resources.resolve()),
                     "--optimizations", "phases"],
                    cwd=work, capture_output=True, text=True, check=True, timeout=180)
                times[index].append(time.perf_counter() - start)
                phases = re.findall(r"SUI_PHASE: (?:initial_best_response|best_response) elapsed_ms=([\d.]+)", result.stdout)
                if not phases:
                    raise ValueError("Missing best-response phase measurements")
                br_times[index].append(sum(map(float, phases)))
                checks = re.findall(r"Total exploitability ([^ ]+) precent", result.stdout)
                if not checks:
                    raise ValueError("Missing best-response measurements")
                observed = json.loads(output.read_text()), checks
                if expected is None:
                    expected = observed
                elif observed != expected:
                    raise ValueError("Strategy or best-response trace changed")

    for i, label in enumerate(("before", "after")):
        print(f"{label}: median wall {statistics.median(times[i]):.3f}s, "
              f"median summed BR {statistics.median(br_times[i]):.1f}ms, wall runs {times[i]}")

if __name__ == "__main__":
    main()
