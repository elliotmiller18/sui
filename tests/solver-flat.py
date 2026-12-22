"""The flat engine against the recursive reference: play, node locks, suit symmetry, storage and resume."""
from concurrent.futures import ThreadPoolExecutor
import json
import os
from pathlib import Path
import re
import runpy
import subprocess
import sys
import tempfile

root = Path(__file__).resolve().parents[1]
bench = runpy.run_path(str(root / "scripts/profile-solver.py"))
cases = {c["name"]: dict(c, iso=0) for c in bench["cases"]()}
home = root / "Sui.app/Contents/Resources/solver"
binary = Path(sys.argv[1]).resolve() if len(sys.argv) > 1 else home / "console_solver"


def run(case, flags="flat", *, iterations=5, threads=2, locks=None, rounds=1, extra=(), error=None,
        mode="holdem", then=None):
    """Return the export, the exploitability readings and the log."""
    with tempfile.TemporaryDirectory(prefix="sui-flat-") as temp:
        path = Path(temp)
        script = bench["script"](case, iterations, 0, threads).replace("set_dump_rounds 1", f"set_dump_rounds {rounds}")
        if locks is not None:
            script = f"set_node_locks {json.dumps(locks)}\n" + script
        (path / "input").write_text(script + (then or ""))
        env = dict(os.environ, SUI_SOLVER_MEMORY_LIMIT_MB="0", SUI_SOLVER_EXPORT_EV="1")
        for name in ("SUI_SOLVER_PREVIEW_PATH", "SUI_SOLVER_STOP_PATH", "SUI_SOLVER_OPTIMIZATIONS"):
            env.pop(name, None)
        args = [binary, "-r", home / "resources", "-i", "input", "-m", mode]
        args += ["--optimizations", flags] if flags else []
        proc = subprocess.run([*map(str, [*args, *extra])], cwd=path, env=env, capture_output=True, text=True, timeout=120)
        if error:
            assert proc.returncode == 1 and error in proc.stderr, (proc.returncode, proc.stderr)
            return None
        assert proc.returncode == 0, proc.stderr
        result = path / "result.json"
        data = json.loads(result.read_text()) if result.exists() else None
        checks = [float(x) for x in re.findall(r"Total exploitability (\S+)", proc.stdout)]
        return data, checks, proc.stdout


def strategy(data):
    return {k: v for k, v in bench["flatten"](data) if "/strategy/strategy/" in k}


def agree(case, flags="flat", reference="safe", label="", **options):
    """Compare every number early, then the quality of play.

    Rounding differs between engines. Regret matching amplifies it wherever a
    hand is nearly indifferent, even between two runs of the reference whose
    input weights differ by one float step. So check every hand after one
    iteration, averages after two, and later that both are equally exploitable.
    An unbeatable hand can earn exactly the same from every action. Rounding
    picks its first mix, so allow one such tie per thousand frequencies.
    """
    def pairs(iterations):
        results = [run(case, f, iterations=iterations, **options) for f in (reference, flags)]
        a, b = [dict(bench["flatten"](x[0])) for x in results]
        assert "recursive engine" not in results[1][2], (label, "fell back, so nothing was compared")
        assert a.keys() == b.keys(), (label, "different decisions")
        play = [(abs(a[k] - b[k]), k) for k in a if "/strategy/strategy/" in k]
        # Dividing by a tiny opposing range magnifies rounding. Skip hands that
        # face under 0.01% of the largest one.
        least = max(.01, 1e-4 * max(v for k, v in a.items() if "/ev_mass/" in k))
        value = [(abs(a[k] - b[k]) / case["pot"], k) for k in a
                 if "/ev/" in k and a[k.replace("/ev/", "/ev_mass/")] > least]
        assert play and value, label
        first = [x[1][0] for x in results]
        assert abs(first[0] - first[1]) <= 1e-4 * first[0], (label, first)
        return results[1], play, value
    result, play, value = pairs(1)
    ties = sum(x > 1e-3 for x, _ in play)
    assert ties <= .001 * len(play) and max(value)[0] <= 5e-3, (label, ties, max(play), max(value))
    if options.get("rounds", 1) == 1:
        result, play, value = pairs(2)
        for rows, limit in [(play, 1e-4), (value, 1e-3)]:
            assert sum(x for x, _ in rows) / len(rows) <= limit, (label, max(rows))
        late = [run(case, f, iterations=31, **options)[1][-1] for f in (reference, flags)]
        assert abs(late[0] - late[1]) <= .15 * max(late), (label, late)
    return result


def symmetries(result):
    return int(re.search(r"SUI_FLAT: suit symmetries (\d+)", result[2])[1])


def hand_class(combo):
    ranks = "23456789TJQKA"
    a, b = sorted((combo[:2], combo[2:]), key=lambda c: -ranks.index(c[0]))
    return a[0] + b[0] + ("" if a[0] == b[0] else "s" if a[1] == b[1] else "o")


def lock(tree, path, wanted, mix, keep=lambda combo: True):
    node = tree
    for action in path:
        node = node["childrens"][action]
    combos = [c for c in node["strategy"]["strategy"] if hand_class(c) == wanted and keep(c)]
    assert combos and len(mix) == len(node["actions"]), (wanted, node["actions"])
    return dict(path=path, hand=wanted, actions=node["actions"], combos=combos, mix=mix)


def check_locks(tree, locks):
    for item in locks:
        node = tree
        for action in item["path"]:
            node = node["childrens"][action]
        for combo in item["combos"]:
            assert node["strategy"]["strategy"][combo] == item["mix"], (combo, item)


def plain_play():
    for name in ["srp-river", "multi-size-river", "exact-turn", "srp-turn", "narrow-flop"]:
        flat = run(cases[name])
        agree(cases[name], label=name)
        assert run(cases[name], None) == flat, "flat is the default"
        for threads in (1, 5):
            assert run(cases[name], threads=threads)[:2] == flat[:2], (name, "thread count changed the result")
    # Longer runs approach equilibrium.
    assert run(cases["srp-turn"], iterations=101)[1][-1] < 1
    short = dict(cases["exact-turn"], board="Th,7c,6d,8h", ip="AA,KK,AKs,T9s", oop="QJs,TT,99,87s")
    agree(short, label="short deck", mode="shortdeck")


def node_locks():
    # Pure, mixed and repeated locks for both players at several depths.
    for name, first, second in [("srp-river", "AKs", "QQ"), ("srp-turn", "AJs", "99")]:
        case = cases[name]
        tree = run(case, "safe", iterations=1)[0]
        bet = next(a for a in tree["actions"] if a.startswith("BET"))
        reply = tree["childrens"][bet]
        count = len(tree["actions"])
        oop = sorted({hand_class(c) for c in tree["strategy"]["strategy"]})
        ip = sorted({hand_class(c) for c in reply["strategy"]["strategy"]})
        share = [0.0] * count
        share[tree["actions"].index(bet)] = 1.0
        respond = [.25, .75] + [0.0] * (len(reply["actions"]) - 2)
        locks = [lock(tree, [], h, share) for h in oop[:12]]
        locks += [lock(tree, [], h, [.5, .5] + [0.0] * (count - 2)) for h in oop[12:20]]
        locks += [lock(tree, [bet], h, respond) for h in ip[::3]]
        # A single locked combo of a class leaves its siblings free.
        locks.append(lock(tree, ["CHECK"], ip[1], [1.0] + [0.0] * (len(tree["childrens"]["CHECK"]["actions"]) - 1),
                          keep=lambda c, seen=[]: not seen and not seen.append(c)))
        check_locks(agree(case, label=(name, "locked"), locks=locks)[0], locks)
        flat = run(case, iterations=11, locks=locks)
        check_locks(flat[0], locks)
        free = run(case, iterations=11)
        assert free[1][-1] != flat[1][-1], "locks had no effect"
        # Fixed hands cannot deviate, so a constrained strategy still converges.
        assert run(case, iterations=101, locks=locks)[1][-1] < 1
        assert run(case, iterations=11, locks=locks, threads=7)[:2] == flat[:2]
    run(cases["srp-river"], locks=[dict(locks[0], mix=[.1] * count)], error="Node lock")
    # One console session may solve twice. Old locks must not linger.
    case = cases["srp-river"]
    again = "set_node_locks []\nstart_solve\ndump_result result.json\n"
    tree = run(case, iterations=1)[0]
    pinned = [lock(tree, [], hand_class(next(iter(tree["strategy"]["strategy"]))), [1.0] + [0.0] * (len(tree["actions"]) - 1))]
    assert run(case, locks=pinned, then=again)[0] == run(case)[0]


def suit_symmetry():
    base = dict(cases["narrow-flop"], ip="AA,QQ,AKs,T9s,87s", oop="KK,JTs,A5s,43s", stack=6)
    for board, group in [("Kh,9c,4d", 1), ("Kh,9h,4d", 2), ("9h,9c,4d", 2), ("Kh,9h,4h", 6)]:
        case = dict(base, board=board)
        # Export every turn card, including the ones that were never solved.
        flat = agree(case, label=board, rounds=2)
        assert symmetries(flat) == group, (board, symmetries(flat))
        agree(case, reference="flat,no-symmetry", label=board)
        # Equivalent combos match exactly, so the next street stays symmetric.
        if group == 6:
            rows = flat[0]["strategy"]["strategy"]
            assert rows["JdTd"] == rows["JcTc"] == rows["JsTs"]
    case = dict(base, board="Kh,9h,4d")
    tree = run(case, iterations=1)[0]
    first = [1.0] + [0.0] * (len(tree["actions"]) - 1)
    whole = [lock(tree, [], "JTs", first)]
    single = [lock(tree, [], "JTs", first, keep=lambda c: c[1] == "s")]
    for locks, group in [(whole, 2), (single, 1)]:
        flat = agree(case, label="locked symmetry", locks=locks)
        assert symmetries(flat) == group, "locks and symmetry disagree"
        check_locks(flat[0], locks)
    # A weight on one combo also breaks the symmetry.
    assert symmetries(run(dict(case, oop=case["oop"] + ",AsQs:0.5"), iterations=1)) == 1


def storage():
    def plan(case, flags):
        text = run(case, flags, extra=["--plan-storage", 1])[2]
        assert "Iter: " not in text
        return float(re.search(r"strategy storage: ([0-9.]+)", text)[1])
    deep = cases["default-deep-flop"]
    full, low, reference = [plan(deep, flags) for flags in ("flat", "flat,compact-river", "safe")]
    assert low < .7 * full and full < .51 * reference, (low, full, reference)
    assert plan(dict(deep, board="Th,7h,6d"), "flat") < .65 * full
    for name in ["srp-turn", "narrow-flop"]:
        plain, compact = run(cases[name], iterations=21), run(cases[name], "flat,compact-river", iterations=21)
        assert strategy(plain[0]) == strategy(compact[0]), "averages changed learning"
        assert all(abs(a - b) <= .03 * a for a, b in zip(plain[1], compact[1])), (plain[1], compact[1])
    river = cases["srp-river"]
    assert run(river)[:2] == run(river, "flat,compact-river")[:2], "a selected river is exact"
    # Resume, including locks and symmetric boards.
    tree = run(cases["srp-turn"], iterations=1)[0]
    locks = [lock(tree, [], "AJs", [1.0] + [0.0] * (len(tree["actions"]) - 1))]
    with tempfile.TemporaryDirectory(prefix="sui-flat-state-") as temp:
        for i, (case, flags, fixed) in enumerate([(cases["srp-turn"], "flat", locks), (cases["exact-turn"], "flat,compact-river", None),
                                                  (dict(cases["narrow-flop"], board="Th,7h,6h"), "flat", None)]):
            state = Path(temp) / str(i)
            whole = run(case, flags, iterations=21, locks=fixed)
            run(case, flags, iterations=11, locks=fixed, extra=["--checkpoint", state])
            resumed = run(case, flags, iterations=21, locks=fixed, extra=["--resume", state])
            assert resumed[0] == whole[0] and resumed[1][-1] == whole[1][-1]
            run(case, "safe", iterations=21, locks=fixed, extra=["--resume", state], error="mismatch")
            raw = bytearray(state.read_bytes())
            raw[-5] ^= 128
            state.write_bytes(raw)
            run(case, flags, iterations=21, locks=fixed, extra=["--resume", state], error="Corrupt")
        run(cases["srp-turn"], iterations=21, extra=["--resume", Path(temp) / "0"], error="mismatch")
    # Thirds of a pot leave called bets a rounding step apart. Every menu Sui
    # offers must still use the flat engine.
    sizes = ["25", "33.333333", "66.666667", "75", "150", "300"]
    for pot, stack in [(5.5, 97.5), (6.5, 97.5), (21.5, 90)]:
        for i, a in enumerate(sizes):
            for b in sizes[i:]:
                menu = dict(cases["exact-turn"], board="Th,7c,6d,2h", pot=pot, stack=stack, sizes=f"{a},{b}", raises=3)
                assert symmetries(run(menu, extra=["--plan-storage", 1])) == 1, (pot, stack, a, b)
    agree(dict(cases["exact-turn"], pot=6.5, stack=97.5, sizes="33.333333,75", raises=3), label="uneven rounding")
    # Menus beyond the specialized sizes keep using the recursive engine.
    wide = dict(river, sizes=",".join(str(10 + 7 * i) for i in range(13)), raises=1)
    result = run(wide)
    assert "using the recursive engine" in result[2] and result[:2] == run(wide, "safe")[:2]
    run(river, "flat,half-regret", error="flat requires")


with ThreadPoolExecutor(4) as pool:
    for job in [pool.submit(f) for f in (plain_play, node_locks, suit_symmetry, storage)]:
        job.result()
print("Flat engine passed: reference play, node locks, suit symmetry, deeper export, threads, low memory, resume and fallback.")
