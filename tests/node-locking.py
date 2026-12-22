"""A river bluff becomes profitable when the facing player is locked to fold."""
import json
import os
from pathlib import Path
import subprocess
import tempfile

solver = Path(__file__).resolve().parents[1] / "Sui.app/Contents/Resources/solver"

def solve(directory, locks, flags="baseline", valid=True, oop="AhAc"):
    script = f"""set_pot 4
set_effective_stack 2
set_board Qs,8d,7h,2c,3s
set_range_ip KdJd
set_range_oop {oop}
set_bet_sizes ip,river,allin
set_bet_sizes oop,river,allin
set_node_locks {json.dumps(locks)}
build_tree
set_thread_num 1
set_max_iteration 80
set_print_interval 10
set_accuracy 0
start_solve
set_dump_rounds 1
dump_result result.json
"""
    (directory / "in.txt").write_text(script)
    result = subprocess.run([solver / "console_solver", "-i", "in.txt", "-r", solver / "resources",
                             "--optimizations", flags], cwd=directory, text=True, capture_output=True,
                            env=dict(os.environ, SUI_SOLVER_PREVIEW_PATH="preview.json"), timeout=60)
    if not valid:
        assert result.returncode and "lock" in result.stderr.lower(), result.stderr
        return
    assert result.returncode == 0, result.stderr
    return json.loads((directory / "result.json").read_text())

def lock(node, path, action, probability=1):
    actions = node["actions"]
    return dict(path=path, actions=actions, combos=["AcAh"],
                mix=[probability if a == action else (1-probability)/(len(actions)-1) for a in actions])

with tempfile.TemporaryDirectory() as tmp:
    folder = Path(tmp)
    root = solve(folder, [])
    ip = root["childrens"]["CHECK"]
    bet = next(a for a in ip["actions"] if a.startswith("BET"))
    facing = ip["childrens"][bet]
    root_lock = lock(root, [], "CHECK")
    engines = ["baseline", "safe", "flat", "flat,compact-river"]
    for flags in engines:
        for action, expected_bet in [("FOLD", 1), ("CALL", 0)]:
            reply = lock(facing, ["CHECK", bet], action)
            tree = solve(folder, [root_lock, reply], flags)
            policy = tree["childrens"]["CHECK"]
            bluff = next(iter(policy["strategy"]["strategy"].values()))[ip["actions"].index(bet)]
            assert abs(bluff - expected_bet) < .03, (flags, action, bluff)
            actual = next(iter(policy["childrens"][bet]["strategy"]["strategy"].values()))
            assert actual == reply["mix"]
        mixed = lock(root, [], "CHECK", .25)
        solve(folder, [mixed], flags)
        preview = json.loads((folder / "preview.json").read_text())
        assert next(iter(preview["strategy"]["strategy"].values())) == mixed["mix"]
    # Both hands reach the same response. Only AA must fold; the unlocked set calls.
    reply = lock(facing, ["CHECK", bet], "FOLD")
    call = facing["actions"].index("CALL")
    for flags in engines:
        tree = solve(folder, [dict(root_lock, combos=["AcAh", "QdQc"]), reply], flags, oop="AhAc,QdQc")
        responses = tree["childrens"]["CHECK"]["childrens"][bet]["strategy"]["strategy"]
        for combo, mix in responses.items():
            if combo.startswith("Q"):
                assert mix[call] > .97, (flags, mix)
            else:
                assert mix[call] == 0, (flags, mix)
        solve(folder, [dict(root_lock, mix=[.1,.3])], flags, valid=False)
        solve(folder, [dict(root_lock, path=["FOLD"])], flags, valid=False)
print("Node locking checks passed")
