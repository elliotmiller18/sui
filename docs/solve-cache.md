# Saved data

Everything lives in `~/Library/Application Support/Sui/`. Sui never edits or
deletes a finished strategy package.

| Path | Contents |
| --- | --- |
| `solve-library/UUID/` | One street's solved strategy |
| `hand-studies/UUID.json` | One saved hand, pointing at strategies |
| `preflop-ranges.json` | Range presets |

Active runs use `sui-solves/` in the system temporary directory. A run directory
is removed after it is archived. If archiving fails, the result stays usable there.
Failed and cancelled runs are never archived.

## Strategy packages

A package holds `manifest.json`, `setup.json`, `result.json` and, when present,
`input.txt`, `solver.log` and `preflop.json`. `result.json` is the engine's export
byte for byte: every decision of one street, ending at chance nodes. The next card
gets its own package.

The manifest records the identity below, the original input, iterations and
exploitability, an optional parent package from an earlier street, and the size and
SHA-256 of the strategy and setup. Both are verified before a package is opened
or reused. A package is assembled in a hidden `.pending-*` directory and then
renamed, so a crash cannot leave a partial one in the library. Unknown versions
are left alone.

Importing copies a finished run directory. A run whose app crashed before
archiving can be imported this way.

## Matching

A new solve reuses a package when all of these are identical:

- Exact-combo ranges after board removal, each scaled by its largest weight.
- The flop in any order, then the turn and river; pot and remaining stack.
- Bet sizes, re-raise limit, accuracy, iteration limit and node locks.
- Engine options, and the SHA-256 of the engine, its OpenMP library and lookup tables.

Seat names, history, RAM budget and threads do not matter. Rebuilding the engine
changes its hash, so older packages stop matching. They still open from saved hands
and Load solve.

The match with the lowest exploitability wins. A run stopped early only matches if
it had reached the 2% target. Imported packages never match, because their engine
is unknown. Damaged packages are skipped, and report an error when opened directly.

## Saved hands

A hand stores its table size, rake preset, player profiles, preflop actions,
starting ranges and its solved streets. Each street keeps its own input,
because one package can serve hands with different seats and histories. Streets link
to their parent, so one hand can hold several solved branches. The end of the
current line is stored separately from the current street, which lets a rewind keep
later solves.

The first archived street creates the record, and later streets and actions update
it. Rewinding rebuilds preflop from the saved profiles and actions, and postflop
from the strategy packages. Imported preflop decisions that were not edited are read
from the bundled charts.
