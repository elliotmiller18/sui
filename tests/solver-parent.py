"""Killing the app must stop its solver, leaving no result that looks complete."""
import os
from pathlib import Path
import signal
import subprocess
import sys
import tempfile
import time

home = Path(__file__).resolve().parents[1] / "Sui.app/Contents/Resources/solver"
SCRIPT='''set_pot 6
set_effective_stack 5
set_board Qs,4h,2c,8d,9s
set_range_ip KK,JJ,T9s
set_range_oop AA,AKs,A5s
set_bet_sizes ip,river,bet,33.333333,150
set_bet_sizes ip,river,raise,33.333333,150
set_bet_sizes oop,river,bet,33.333333,150
set_bet_sizes oop,river,raise,33.333333,150
set_raise_limit 2
build_tree
set_thread_num 1
set_accuracy 0
set_max_iteration 100000
set_print_interval 1000
start_solve
set_dump_rounds 1
dump_result result.json
'''


def alive(pid):
    try:
        os.kill(pid, 0)
        return True
    except ProcessLookupError:
        return False


def wait(condition, seconds):
    deadline = time.monotonic() + seconds
    while not condition():
        assert time.monotonic() < deadline, log.read_text() if log.exists() else "no log"
        time.sleep(.01)


# The host is the app's own runSolver, without its window.
with tempfile.TemporaryDirectory(prefix="sui-parent-") as temp:
    work = Path(temp)
    log = work / "run/solver.log"
    (work / "input.txt").write_text(SCRIPT)
    host = subprocess.Popen([sys.argv[1], home, work], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    solver = None
    try:
        wait(lambda: log.exists() and "SUI_ITERATION: " in log.read_text(), 30)
        solver = int(next(x for x in log.read_text().splitlines() if x.startswith("SUI_PARENT_GUARD: ")).split()[1])
        assert alive(solver)
        host.kill()
        host.wait(timeout=5)
        wait(lambda: not alive(solver), 5)
        assert "SUI_PARENT_EXIT:" in log.read_text() and not (work / "run/result.json").exists()
    finally:
        host.kill()
        host.wait()
        if solver and alive(solver):
            os.kill(solver, signal.SIGKILL)
print("Parent lifetime passed.")
