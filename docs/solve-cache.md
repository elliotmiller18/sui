# Saved solves and cache format

GUI solves are saved automatically under
`~/Library/Application Support/Sui/solve-library/`. This is user study data,
not an OS-evictable cache. Saved solves survive resets, new flops and app restarts.
The library can browse/open packages and import completed run directories.
Original imported directories are copied, never moved or deleted.

## What a save writes

The GUI requests `set_dump_rounds 1` in both normal and Low memory mode.
Each new street export includes the betting decisions for that street,
including alternative bets, raises and responses. A chance node marks where
a card is needed. It contains no strategies for the possible next cards.
Choosing a card solves or reuses a package for that board and its conditioned
ranges. Solving more branches can therefore grow the library.

The desktop writes a hand record automatically after each archived street and
subsequent action. Save solve updates that record and its name. It can also
archive a temporary result if the initial archive failed. Unmodified strategy
packages are shared across saves and matching requests. Explicit imports
preserve the source export as supplied, including any extra streets it contains.

### Small hand measurement

[The storage regression](../tests/solve-storage.swift) plays a standalone
Low memory hand with T9s against JTs,43s, a 6 BB pot, 4 BB behind, one
third-pot size, no re-raises and checks on each street. Each strategy had
four decision nodes. The flop and turn each ended at three chance markers
with zero child cards. These are logical file sizes from one test run.

| Board | Iterations | Strategy JSON bytes | Package bytes including strategy |
| --- | ---: | ---: | ---: |
| Qs 8d 7h | 11 | 2,698 | 6,786 |
| Qs 8d 7h 2c | 21 | 3,102 | 8,779 |
| Qs 8d 7h 2c 3s | 11 | 2,472 | 8,007 |

The three packages and a 2,978-byte hand record totaled 26,550 bytes.
Saving, renaming, reopening, rewinding and repeating the flop left the package
contents, file identifiers and modification times unchanged. The repeated
flop created a new hand record pointing to the existing strategy.
Larger ranges, additional actions and embedded preflop profiles increase
these sizes. Log lengths vary. File lengths measure neither filesystem
allocation nor physical SSD writes.

Before streaming, the same hand replaced a temporary preview file 43 times.
The GUI now sends those frames over a pipe and keeps the latest complete
frame in RAM. It still writes progress logs, setup and completed results.
In a separate one-thread, 11-iteration comparison, normal and Low memory
flop exports each matched their respective prior engine outputs byte for
byte. The engine fingerprint changes with the build, so older packages
still open explicitly but can miss automatic matching.

## Full-hand studies

The user-facing Save solve / Load solve library also stores one versioned JSON
record per hand under `~/Library/Application Support/Sui/hand-studies/`. These
records reference immutable strategy packages rather than copying large solver
exports for each action. Each street reference retains its request-specific input,
so a shared strategy cache hit never replaces the hand's seat names or history.

A hand records table size, preflop library preset, player profiles, preflop actions,
starting active-player ranges, street references, the current node's action history,
and explicit parent links between street references. Its branch tip is separate
from its current street, allowing a rewind to retain compatible later solves.
Alternative solved branches remain referenced by the same hand. Saving updates the
same hand UUID atomically; new hands receive new UUIDs.

Node rewind reconstructs preflop from the saved presets and actions, and replays
postflop actions against the archived street tree. This restores conditioned
ranges, commitments, pot and remaining stacks. Automatic preflop folds have no
independent decision node. Old strategy packages remain readable and can be
associated into a hand using their existing lineage; missing preflop metadata is
not guessed.

## Identity and reuse

A versioned identity stores a canonical request and the actual engine/data
fingerprint. It includes:

- Effective exact-combo ranges after board removal, normalized independently by
  their maximum weight. Class ranges and equivalent exact combinations match.
- The unordered flop followed by ordered turn/river cards, pot and effective stack.
- Bet sizes, re-raise cap and all generated solver-script settings, including
  accuracy, iterations, isomorphism and export depth. The text keeps a fixed
  thread line. The thread preference is left out because it cannot change results.
- SHA-256 of the console executable, lookup tables and bundled OpenMP runtime,
  plus the effective implementation/precision selection. Low memory uses
  `flat,compact-river` and has a separate identity from the default `flat`.

RAM budget, seat names and action-history display labels are not strategic
inputs. A cache hit uses the new request's labels/history when displaying it;
the stored package retains its original study context. The canonical request includes node locks, keyed by street action path and hand class, with the exact combos, legal actions and fixed frequencies.

Hashing is streamed and remembered while engine/data file signatures stay
unchanged. Lookup reads manifests rather than loading every strategy tree.
Damaged or unsupported packages are skipped for matching and left intact.
Opening a damaged package reports an error. Matching prefers the lowest measured
exploitability. A normally completed run can be reused even if it reached the
iteration cap; early-stopped results are reused automatically only if their
reported exploitability reached the current 2% target. Other stopped results
remain available for explicit study. Imported results have unknown engine
provenance and are never automatically matched to a new solve.

## Package version 1

Each UUID-named directory contains `manifest.json`, `setup.json`, `result.json`,
and, when present, `input.txt`, `solver.log` and `preflop.json`.

The manifest records its schema version, UUID/date, canonical identity, original
input, convergence/iteration information (including the measurement iteration),
an optional earlier-street parent UUID, and an artifact catalog. The catalog
contains kind, version, relative filename, byte count, SHA-256 and string metadata.
The root strategy and setup are verified before opening or reusing a result.
Parent links restore earlier streets without assuming that another solve of the
same board belongs to the current hand.

Publication stages completed files in a hidden directory, then atomically
renames it. The archive requests copy-on-write file clones where supported
and falls back to ordinary copies on other volumes or filesystems. An edit
to an import source cannot alter the archive. It never copies resource links, preview frames,
solver checkpoints or memory-mapped training arrays. Incomplete/failed/cancelled
runs are not promoted. Temporary run data is removed only after a successful
archive. A failed archive leaves the usable temporary result and displays the
save error. Unknown package versions are preserved, not migrated destructively.
A crash during publication can leave a hidden `.pending-*` directory; it is not
listed or reused as a completed study.

Setup is also written before the solver process starts. If a completed export
survives a GUI crash before archiving, its temporary run directory can be imported.
A root-only preview cannot replace a full playable export.

## Future action EVs

`result.json` is copied byte for byte, preserving unknown fields such as current
node EVs and any future per-action EV export. Cache storage never reconstructs
strategy JSON from the Swift display model.

`attachArtifact` can enrich the same package with a separate versioned JSON
artifact, such as `action-ev`. It atomically updates the manifest without
rewriting the strategy. A per-package file lock serializes enrichment across app
processes. Artifact hashes and capability-aware lookup let a future EV view
require both `strategy` and `action-ev`; an older strategy-only entry does not
pretend to contain EVs. Old packages remain studyable when capabilities are added.

An action-EV artifact must declare BB units, its reference (for example expected
final stack or net stack change with a precise treatment of sunk costs), and
player perspective. Its future payload schema must also identify each node path,
player, exact hole-card combo and action order. Values must be exported from
policy evaluation by the solver; frequencies and equity do not supply action EV.
This change supplies the storage contract, not the EV display or evaluation
schema. Missing EV data may require a new export/solve; the cache does not infer it.

## Regression coverage

`tests/solve-cache.swift` exercises canonical matching, restart/reopen of an actual
solver result after deleting its temporary directory, engine/data invalidation,
corruption and partial-output handling, stopped/imported results, parent links,
non-deletion on new flops, and an optional action-EV attachment. Every test uses
an isolated temporary library and removes its outputs.

`tests/solver-parent.py` verifies the native lifetime channel after abrupt parent
death, including the real Swift launcher. `tests/grid-rendering.swift` stresses
collapsed layouts, cached fonts, preview updates and resizing without creating
image files or UI windows.
