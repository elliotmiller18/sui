# Saved solves and cache format

GUI solves are saved automatically under
`~/Library/Application Support/Sui/solve-library/`. This is user study data,
not an OS-evictable cache. Saved solves survive resets, new flops and app restarts.
The library can browse/open packages and import completed run directories.
Original imported directories are copied, never moved or deleted.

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
  accuracy, iterations, threads, isomorphism and export depth.
- SHA-256 of the console executable, lookup tables and bundled OpenMP runtime,
  plus the effective implementation/precision selection.

RAM budget, seat names and action-history display labels are not strategic
inputs. A cache hit uses the new request's labels/history when displaying it;
the stored package retains its original study context. Node locks or other
future solver settings must enter the canonical request before reuse is allowed.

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

Publication copies only completed export files to a hidden staging directory,
then atomically renames it. It never copies resource links, preview frames,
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
