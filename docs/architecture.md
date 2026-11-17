# Architecture

`Sources/main.swift` handles CLI commands and starts the AppKit UI in
`Desktop.swift`. `CardPicker.swift` supplies the board selector. `Core.swift`
parses hand ranges and creates grid charts with combination-weighted totals.

`Preflop.swift` follows imported libraries through position order, action
history, folds and raises. It carries cumulative exact hand weights, pot and
remaining stacks into heads-up postflop play. Only two entrants are supported
by the continuing UI; absent table positions reuse source charts as labeled.

`Postflop.swift` creates solver scripts and reads the exported strategy tree.
The selected sizes apply to both players' bets, raises and donks on every
street. All-in is optional; fractional sizes always cap at remaining stacks.
Raise sizes use the pot after calling. The fork preserves fractional wagers,
filters illegal sizes and deduplicates capped actions. Default sizes are
1/3 and 1.5x pot. The app exposes 0–2 raises per street, defaults to 2 and
emits set_raise_limit before build_tree, adding one because the engine
counts the opening bet. The opening bet is excluded from
that count. This setting is stored in setup.json and carried to later streets
and budget retries. Check/call/fold remain available where legal.

`Solver.swift` runs the console in a fresh output directory on a background
queue, with cancellation, no default timeout and progress from the
log. Strategy-array estimates above the user-selected RAM budget are
rejected before training. Its initial default is half physical RAM, capped
at 8 GiB. A typed storage-limit error carries the exact estimate into a
Cancel/retry sheet; retry explicitly raises the limit to the required whole
GiB and resubmits the same input in a new directory. The RAM budget is saved in
setup.json, carried between streets and remembered in the UI. Other scratch allocations are not included in that
estimate. Solves target 2% exploitability with up to four threads and 200
iterations. Current defaults disable suit isomorphism.

Future streets are modeled but only the current street is exported. After a
card is chosen, the app solves again using action-conditioned exact ranges,
current pot/stacks and the selected sizes. Changes to size checkboxes affect
the next solve, not an already-exported decision. Active runs use the system temporary directory's `sui-solves/`. Completed GUI
exports are archived by SolveCache.swift in Application Support. Session rewind
references those packages as unowned, so branch replacement cannot delete them.

The engine is compiled by `scripts/solver/CMakeLists.txt`, rather than the
upstream GUI build. `build-solver.sh` bundles its OpenMP dependency using a
relative loader path, expands the lookup tables and includes corresponding
engine source and licenses. `build.sh` compiles Swift and writes `Info.plist`.
The SDK/overlay fallback accommodates mixed Apple Swift 5.10 installations
without changing system files.

Tests run against an isolated copy, including real narrow-range solver calls.
Their workspace, output, and compiler caches are removed by `scripts/test.sh`.

The Save range slot becomes Cancel during a solve and stays enabled. It cancels the current process, escalates
to SIGKILL if needed after two seconds, and waits for worker completion before
resetting the hand. Cancelled results are discarded. Each solve uses a fresh
controller, so cancellation cannot poison later solves. CLI users may still
set an explicit --timeout; the GUI has no deadline.

HandHistoryAction records street/board, acting seat, the original action label
and displayed BB amount. Preflop records include automatic navigation folds;
PostflopHandoff and PostflopInput carry these into postflop. Postflop appends an
action only after validation, before mutating the pot/stack used for its label,
and copies history into nextStreetInput. Setup JSON retains prior-street history.
Desktop draws the record as colored tiles grouped by street in a separate
scrolling panel. Table/rake/mode controls are setup-only. Betting/RAM controls
are visible for initial solves and pending next-street solves, then hidden
while navigating a solved street. Each next-street solve can change sizes
without changing the already-solved earlier street.

Postflop.currentChart retains exact strategy vectors keyed by unordered hole
cards alongside the reach-weighted hand-class average. Chart.combinations
creates four suited, twelve offsuit, or six pair cells, checks board blockers
and current reach, and never substitutes a class average for missing exact
postflop data. Class-only preflop charts explicitly reuse their frequencies.
FrequencyView owns the selected-hand spade disclosure; SuitBreakdown.swift
renders compact cells with native percentage tooltips and accessibility labels.

The console engine also has opt-in implementation experiments selected by
`--optimizations` or `SUI_SOLVER_OPTIMIZATIONS`. Sui forwards its optional
`--solver-optimizations` selection to child solvers; omission retains baseline
behavior. Exact and reduced-precision presets, checkpoint format, file-backed
state limitations and profiling results are documented in
[solver-optimization-experiments.md](solver-optimization-experiments.md).

Editable preflop profiles are stored by table size, seat and stakes in the user's
Application Support directory. Each profile maps decision histories to four-way
hand mixes (Call and Limp occupy separate storage slots for compatibility, but
only one is legal and shown at a decision). Edit mode snapshots the selected
profiles; discard restores them exactly and save commits the edited profile.
Preflop applies these frequencies to actual cumulative reach before
creating its PostflopHandoff. Original library reach is retained separately when
conditioning a later source chart after an earlier edit. RangeEditor.swift draws
the pie and percentage inputs inside an in-window visual-effect overlay.

During a solve the grid traces the union of the OOP root range's hand cells.
Core.rangeBorderSegments omits shared edges. The existing progress polling timer
also drives the pulse and monotonic elapsed time; the native spinner stays active
until export completes. Exploitability displays its latest measurement without a
second iteration label.


SolveCache.swift canonicalizes effective exact-combo ranges, flop order and sizes,
then fingerprints the full request with engine, lookup-data and implementation
identity. It publishes self-contained packages by atomic directory rename and
validates artifact hashes before reuse. SolveLibraryView.swift browses and imports
completed packages. Optional artifact capabilities support future per-action EV
exports without discarding the strategy JSON. See [cache format](solve-cache.md).

A GUI-launched console receives an inherited stdin lifetime pipe. Its native
watcher exits immediately on EOF; it does not depend on a GUI quit callback,
iteration completion, or main-thread health. Raw CLI runs omit this guard. The
Swift process runner keeps the writer alive until the child exits and writes
setup before launch. Failed and cancelled runs are never promoted to the library.

Grid text uses bounded, cached fonts and measured attributed labels. Collapsed or
nonfinite layout geometry is rejected before drawing or converting hit-test
coordinates, avoiding the invalid font-size path seen in the November 13 crash.


HistoryToolbar uses a filling layout and both NSView and NSStackView hugging
priorities so visible controls keep their natural width and history takes the
remaining space. ActionHistoryScrollView clamps scrolling after layout, hides
the indicator when content fits, follows appended actions, and preserves the
position of unchanged history. Rewinding to shorter history resets to the start;
rebuilding the street buttons does not change the viewport width.
