"""Future river averaging, memory plans and current-street re-solves."""
import json
import math
import os
from pathlib import Path
import re
import runpy
import struct
import subprocess
import sys
import tempfile

root = Path(__file__).resolve().parents[1]
bench = runpy.run_path(str(root / "scripts/profile-solver.py"))
cases = {c["name"]: c for c in bench["cases"]()}
home = root / "Sui.app/Contents/Resources/solver"
binary = Path(sys.argv[1]).resolve() if len(sys.argv) > 1 else home / "console_solver"
compact = "safe,compact-river"


def run(case, flags=compact, *, iterations=11, threads=4, plan=False, limit=1024,
        extra=(), error=None, rounds=1):
    with tempfile.TemporaryDirectory() as temp:
        path = Path(temp)
        script = bench["script"](case, iterations, 0, threads)
        script = script.replace("set_dump_rounds 1", f"set_dump_rounds {rounds}")
        (path / "input").write_text(script)
        args = [binary, "-r", home / "resources", "-i", "input", "--optimizations", flags]
        if plan:
            args += ["--plan-storage", "1"]
        env = dict(os.environ, SUI_SOLVER_MEMORY_LIMIT_MB=str(limit),
                   SUI_SOLVER_EXPORT_EV="1", SUI_SOLVER_PREVIEW_PATH="preview.json")
        proc = subprocess.run([*args, *extra], env=env, cwd=temp, capture_output=True,
                              text=True, timeout=120)
        if error:
            assert proc.returncode == 1 and error in proc.stderr, proc.stderr
            assert not (path / "result.json").exists()
            return
        assert proc.returncode == 0, proc.stderr
        if plan:
            assert "Iter: " not in proc.stdout
            assert not (path / "preview.json").exists()
            assert not (path / "result.json").exists()
            return float(re.search(r"strategy storage: ([0-9.]+)", proc.stdout)[1])
        data = json.loads((path / "result.json").read_text())
        assert all(math.isfinite(v) for _, v in bench["flatten"](data))
        return data, (path / "preview.json").read_bytes()


def strategy(data):
    return {k: v for k, v in bench["flatten"](data) if "/strategy/strategy/" in k}


def regrets(file):
    raw = file.read_bytes()
    length = struct.unpack_from("<Q", raw, 17)[0]
    identity = json.loads(raw[33:33 + length])
    offset = 33 + length
    for node in identity["nodes"]:
        if "actions" not in node:
            continue
        compact_row = "riverAverage" in identity and node["round"] == 3
        for i in range(6 if compact_row else 5):
            size = struct.unpack_from("<Q", raw, offset)[0]
            offset += 16
            if i == 0:
                yield raw[offset:offset + size]
            offset += size
    assert offset == len(raw)


for c in cases.values():
    assert run(c, plan=True, limit=20480) <= 20480
deep = cases["default-deep-flop"]
assert run(deep, "safe", plan=True, limit=40000) > 24000000000 / 2**20
run(deep, compact + ",safe", plan=True, limit=20480, error="SUI_MEMORY_LIMIT")
run(deep, plan=True, limit=8192, error="SUI_MEMORY_LIMIT")
for flag in ["spill", "mapped"]:
    run(deep, "safe," + flag, plan=True, error="Unknown optimization")
run(deep, "memory,compact-river", plan=True, error="float32 regrets")

# Only future rivers can change. A directly selected river is exact.
river = cases["srp-river"]
assert run(river) == run(river, "safe")
for name in ["isomorphic-flop", "srp-turn"]:
    case = cases[name]
    original, frame = run(case, "safe")
    packed, preview = run(case)
    assert strategy(original) and frame == preview and strategy(original) == strategy(packed)
    assert run(case, threads=1) == (packed, preview)
    if name == "srp-turn":
        # Apply check, bet, call and deal the next card using the real mixed
        # frequencies. Both paths must hand the same ranges to a fresh solve.
        deal = bench["conditioned_turn"]
        selected = deal(case, packed)
        assert selected == deal(case, original)
        assert len(selected["board"].split(",")) == 5
        assert run(selected) == run(selected, "safe")

# Exercise non-specialized sizes, multi-street export, checkpoint identity,
# unchanged learning regrets across every hidden river and resume.
case = dict(cases["exact-turn"], sizes="25,50,75,100,150", raises=1, stack=18)
with tempfile.TemporaryDirectory() as tmp:
    ref, packed, half = [Path(tmp) / name for name in ("ref", "packed", "half")]
    run(case, "safe", extra=["--checkpoint", ref])
    final = run(case, extra=["--checkpoint", packed], rounds=2)
    learning = list(regrets(ref))
    assert learning and learning == list(regrets(packed))
    assert packed.stat().st_size < ref.stat().st_size
    run(case, iterations=4, extra=["--checkpoint", half])
    assert run(case, extra=["--resume", half], rounds=2) == final
    run(case, "safe", extra=["--resume", half], error="mismatch")
    def validate(node):
        if isinstance(node, dict):
            if "strategy" in node and "actions" in node and "node_type" in node:
                for probs in node["strategy"]["strategy"].values():
                    assert min(probs) >= 0 and abs(sum(probs) - 1) < 1e-5
            for child in node.values():
                validate(child)
    validate(final[0])
print("River storage passed. Plans, rejected disk flags, exact learning and selected river, CDF, resume and threading.")
