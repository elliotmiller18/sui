"""Exercise zero-mass exact combos through the normal solver CLI."""
import math
import re
import subprocess
import sys
import tempfile
from pathlib import Path

bundle = Path(__file__).resolve().parents[1] / "Sui.app/Contents/Resources/solver"
binary = Path(sys.argv[1]).resolve() if len(sys.argv) > 1 else bundle / "console_solver"

def solve(ip):
    with tempfile.TemporaryDirectory() as directory:
        request = Path(directory) / "input.txt"
        request.write_text(f"""set_pot 4
set_effective_stack 10
set_board Qs,8d,7h,2c,3s
set_range_ip {ip}
set_range_oop AhKh
set_bet_sizes ip,river,bet,50
set_bet_sizes oop,river,bet,50
build_tree
set_thread_num 1
set_accuracy 0
set_print_interval 1
set_max_iteration 4
start_solve
""")
        return subprocess.run([str(binary), "-i", str(request), "-r", str(bundle / "resources")],
                              cwd=directory, capture_output=True, text=True, timeout=60)

def trace(ip):
    result = solve(ip)
    result.check_returncode()
    values = re.findall(r"Total exploitability ([^ ]+) precent", result.stdout)
    assert values and all(math.isfinite(float(v)) for v in values)
    return values

assert trace("AhQh,AdKd") == trace("AdKd")
invalid = solve("AhQh")
assert invalid.returncode != 0 and "no compatible deal" in invalid.stderr
print("Root reach checks passed")
