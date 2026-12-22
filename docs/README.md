# Documentation map

| Need | Document |
| --- | --- |
| Use the app | [Usage](usage.md) — task instructions for implemented behavior |
| Run terminal commands | [CLI](cli.md) |
| Design or change a feature | [Product](product.md) — vocabulary, states, Fxx feature contracts |
| Find menus, gestures and shortcuts | [Interactions](interactions.md) — command IDs, availability, draft boundaries, decisions |
| Understand the code | [Architecture](architecture.md) |
| Understand saved hands and strategies | [Saved data](solve-cache.md) |
| Check source chart assumptions | [Preflop sources](../assets/solver/preflop/README.md) |
| Choose future work | [Roadmap](roadmap.md) |
| Distribute the app | [Sharing](sharing.md) |
| Understand memory limits | [Solver memory](solver-memory.md) |
| Understand the solving engine | [Flat engine](solver-flat.md) |
| Configure and benchmark engine experiments | [Solver optimization options](solver-optimization-experiments.md) |

Product and interaction contracts describe observable behavior. Architecture
explains mechanisms; storage formats belong in Saved data. Usage should stay
short and task-based rather than repeat implementation details.

## Making a change

1. Read the relevant feature in Product and command/state rule in Interactions.
2. Record unresolved design choices in the Interactions Decisions table. Use
   Proposed until implementation and verification exist.
3. Update the shared command catalog for app-owned command changes. Buttons,
   menus and shortcuts must share availability and dispatch.
4. Update the affected task and implementation notes; add a behavioral check.
5. Run `python3 scripts/check-docs.py` and the tests affected by the change.

See [Product's change discipline](product.md#change-discipline) for the full rule.
Avoid copying the same command table into several documents. Interactions owns
that inventory; Usage links to it and shows only the inputs needed for each task.

## Development tools

`scripts/test.sh` runs the CI regression suite in an isolated build. Use
`--preflop`, `--sizes`, `--flop`, or `--handoff` to run just that group.

The [solver profiling and summary tools](solver-optimization-experiments.md#reproducing-the-comparisons)
compare flags on one engine. The [memory comparison](solver-memory.md)
compares two executables and requires a saved baseline. The
[preflop importer](../assets/solver/preflop/README.md#reproduce-extraction)
reproduces the bundled chart data from the documented provider inputs.
Local benchmark reports, binaries, and exact replay inputs are archived under
`docs/local/`.
