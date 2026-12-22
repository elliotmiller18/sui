# Product behavior

This document defines Sui's feature vocabulary, workflows and persistence rules.
[Interactions](interactions.md) owns control locations, commands, shortcuts and
availability. [Usage](usage.md) explains tasks. [Architecture](architecture.md)
explains implementation. Changes marked **Proposed** are not implemented promises.

## Vocabulary

| Term | Meaning |
| --- | --- |
| Hand | One sequence from preflop through its chosen board cards and actions. |
| Decision / node | A player's opportunity to act, before the action is taken. |
| Range | Hand or exact-combination weights for one player at a point in the hand. |
| Range preset | A named, reusable player profile containing action mixes indexed by preflop decision. |
| Solve | The user-facing saved full hand, including player presets, starting active-player ranges, actions and linked postflop strategies. |
| Street strategy | An immutable solver export for a particular street setup; several saves can reuse the same export. |
| Study | Internal `HandStudy` storage name for a saved solve. Use **solve** in the UI. |
| Rake preset | NL50 / NL500 imported preflop assumptions, or Unraked manual mode. It does not configure postflop rake. |
| Reach | The weight remaining for a player's hands after that player's previous actions and board removal. |

Editing preflop mixes does not compute a preflop equilibrium. Editing starting
ranges does not lock actions inside a postflop strategy.

## Product rules

- The single header row contains Game, Range and Load solve. Save solve appears
  before Load solve in postflop. During preflop range editing, direct editor
  controls take the place of Range. Solver controls appear during a run.
- A saved solve represents the full hand; individual streets are storage details.
- Each player's range is independent. Copying from another table size or position
  is allowed and does not claim that the source was solved for the destination.
- Editing an existing saved preset and creating a copy are explicit alternatives.
  Bundled chart data is immutable.
- Rewind returns to the decision **before** the selected action, including reraises.
  Automatic folds have no independent decision.
- Empty strategy areas remain empty. Keep persistent copy functional; use
  tooltips for optional explanations and source assumptions.
- Postflop solving is heads-up and no-rake. There is no bundled unraked GTO pack.

## Workspace states

| State | Entry | Main behavior | Exit |
| --- | --- | --- | --- |
| Preflop decision | Launch, a loaded preflop solve, or rewind | Inspect a chart; select an action; choose Edit range | Another decision, editing, handoff, or hand end |
| Preflop range editing | Edit range | Change legal action mixes; load a source decision; save a preset | Use range keeps the range in play and marks changed mixes as unsaved; Save range commits; Discard changes restores the entry snapshot |
| Flop setup | Preflop closes with two players and chips behind | Carry ranges/pot/stacks; choose settings and flop | Solve, starting-range editing, or rewind |
| Standalone postflop setup | Postflop mode | Supply board, pot, remaining stack and two ranges | Solve or starting-range editing |
| Starting-range editor | Edit range after preflop / in postflop | Edit each active player's hand weights in a local modal draft | Apply changes the setup; Cancel leaves it unchanged |
| Solving | Submit a valid setup | Preview iterations, elapsed time, progress; Stop now or Cancel | Solved street, previous street, setup or error |
| Solved street | Completed solve / loaded strategy / rewind | Inspect exact combo strategies and choose actions | Another decision, next-card setup, or hand end |
| Next-card setup | Street reaches a chance node | Choose settings and a compatible turn/river card | Next street solve or rewind |
| Hand ended | Fold, called all-in, final river decision | Show ending status; earlier decisions remain navigable | Rewind or load |
| Modal overlay / sheet | Name, percentages, browser or card picker | Local actions own focus; background commands must not leak through | Apply/Save/Load/Continue, or Cancel |

States overlap: an overlay sits over a workspace state; solving is a background
operation with a restricted UI. A range-edit transaction and a per-hand percentage
dialog are separate drafts.

## Features

### F01 — Configure a hand

**Purpose:** choose table size and preflop assumptions, or enter a standalone spot.

**Entry points:** Game in the header opens the rake, table size and mode controls.
Open a saved hand through Load solve → table size → Preflop/Postflop → item.

**Behavior:** preflop uses 100 BB, 0.5/1 blinds and no ante, for 2–9 players.
NL50 uses imported charts; NL500 is six-player only. Unraked starts with manual
fold/check decisions. Table, mode or rake changes start a fresh flow. Explicitly
loaded player presets can come from other table sizes.
Preflop grids and inspectors display raises and all-ins first, then any
call, limp or check, with fold on the right. The order applies across rake
presets and while editing.

**Cancel / unsaved:** setup changes offer Save / Discard / Cancel for changed
range drafts. Cancel restores the prior selector value. Game changes are
blocked while solving. Between solves, changing the setup keeps the previous
solved streets available through history (F05). See [D02](interactions.md#decisions).

**Persistence:** table/rake and preflop profiles live in saved solves. Re-raise
limit and RAM budget are remembered separately; no remembered launch rake is promised.

**Implementation:** [Desktop](../Sources/Desktop.swift), [Preflop](../Sources/Preflop.swift).
**Verification:** [flow-smoke](../tests/flow-smoke.swift),
[hand-studies](../tests/hand-studies.swift), [study-controller](../tests/study-controller.swift).

### F02 — Edit and reuse player presets

**Purpose:** model individual players, including mixtures of source table sizes.

**Entry points:** Range → Load range or Edit range. Save range appears in the
editor after strategy edits and under Range for an applied unsaved range.
The left tree follows rake → table size → position. Preflop Load range opens at
the current hand's rake, table size, and acting seat. The right pane has the same
filters and sortable columns for name, position, rake, table size, and creation
date. Selecting a row shows the full preset name below the list. Missing
creation dates stay unknown.
The browser starts with saved presets only. Show default ranges adds bundled
charts and makes the blank manual range available throughout its seat category.
Selecting a tree parent includes its descendants.

**Behavior:** outside editing, grid clicks select a hand. During editing, drag
selects a rectangle; Shift-click adds a hand and Shift-drag adds a rectangle.
Escape clears the focused grid's selection. Clicking outside a multi-hand group
clears it without editing the clicked hand; dragging still starts a new rectangle.
Left/right-clicking a selected hand cycles/edits the entire group. The clicked
hand determines the next pure action for the whole group. A group percentage
editor starts with the combination-weighted mean and applies its entered mix to
every selected hand. Its compact selection title shrinks/wraps in a fixed viewport. Raise/Fold and the applicable Limp/Call/Check must total 100%.
Source raise sizes are retained where available; fallback sizes are 2.5 BB opens
(3 BB SB) and 3× reraises, capped at 100 BB. A saved profile can hold many decisions.
Missing custom decisions use a source chart when available, otherwise fold/check.
Unraked never silently uses raked source charts.

**Reuse:** position categorizes the preset library; it does not restrict where a
range can be used. Loading a preset into any seat applies it and returns to play
without saving a duplicate or entering editing. The hand retains its own copy.
Use range applies changed mixes to the hand with an unsaved flag. Undo/redo
preserves the distinction between edits and reuse.

**Save:** loading and entering edit mode do not ask for a save target. When saving
a loaded or saved preset, choose Edit range to update its source decision, or
Save a copy for an independent identity and name. The library rejects a save
when another preset has the same decision keys and action mixes, regardless of
name or library category. The message names the existing range.
Cross-table imports remap legal passive actions without modifying other players' profiles.

**Cancel / unsaved:** Discard changes restores the complete entry snapshot.
Cancelling a save-name dialog keeps the transaction and aborts a pending exit.
Changed percentage dialogs offer Save / Discard / Cancel; local Save applies into
the outer draft. Navigation, configuration, window close and quit resolve changed
range drafts before continuing. Loading another range resolves actual unsaved edits before opening the browser.
Cancelling the browser leaves the current applied range unchanged. An unchanged prepared editor closes without a false dirty prompt.

**Undo:** Edit → Undo/Redo (⌘Z/⇧⌘Z) reverses each editing batch in one step,
including the affected selection. A new edit clears redo. History is local to the
edit transaction; saving/discarding ends it. Focused text fields retain native
text undo. Selection gestures do not consume edit history. Loading a new range
returns to play and ends the current edit transaction.

**Persistence:** `preflop-ranges.json`, scoped by source table/position/rake.
Each saved decision derives internal tags from its saved betting line. The tags
identify the most recent action by an opponent still in the hand and retain bet
sizes. For example, a limp is a call to 1 BB. Folds, including automatic folds,
and the acting seat's earlier actions are skipped when choosing the tagged action.
The browser lists every saved decision in its position category.
A full-hand save embeds its player profiles and starting ranges; it is not only
a pointer to a mutable preset. See [cache/storage](solve-cache.md).

**Implementation:** [PreflopRangeStore / profiles](../Sources/Preflop.swift),
[RangeEditor](../Sources/RangeEditor.swift), [RangePresetPicker](../Sources/SolveLibraryView.swift).
**Verification:** [preflop-ranges](../tests/preflop-ranges.swift),
[hand-studies](../tests/hand-studies.swift), [study-controller](../tests/study-controller.swift),
[draft-exit](../tests/draft-exit.swift), [range-selection](../tests/range-selection.swift),
[range-browser](../tests/range-browser.swift).

### F03 — Edit starting ranges after preflop

**Purpose:** change each remaining player's range before solving a new flop.

**Entry points:** Edit range in handoff, standalone setup or a loaded postflop solve.

**Behavior:** select the player, select hand groups with the same rectangle/Shift
controls, edit their weights or inclusion percentages, or load a source's Raise,
Call/Limp or Continue range. Saving a range preset and applying the draft to the
hand are separate operations. Applied edits can be saved later through Range → Save range.
Applying changed ranges returns to flop setup. The prior strategy and its
original ranges remain available until another solve succeeds.
Group edits and preset loads have a local undo/redo history. Exact-combination starting ranges cannot be flattened by this class editor:
Sui reports that limitation and preserves the data.

**Cancel / unsaved:** changed weights offer Save / Discard / Cancel on close or
Escape. Save stores each changed player's preset, then applies the ranges before
leaving; invalid input, failed writes or cancelled naming keep the editor open.
Previously completed preset writes remain durable if a later player save is
cancelled. Apply directly still changes hand inputs without requiring preset saves.

**Persistence:** applied starting ranges are included when the hand is saved/solved.
**Implementation:** [ActiveRangesEditor](../Sources/SolveLibraryView.swift), [Desktop](../Sources/Desktop.swift).
**Verification:** [study-controller](../tests/study-controller.swift), [hand-studies](../tests/hand-studies.swift).

### F04 — Solve and advance postflop

**Purpose:** compute strategies for supplied heads-up ranges and study a line.

**Entry points:** Solve spot, Choose board, Choose flop/turn/river and Continue.

The dice button lives inside the card picker. It deals three distinct cards
in board or flop setup, including first-solve locks. This replaces any turn or
river in the draft. With both ranges available, the flop must leave a compatible
pair of hands. On the turn or river, the dice select one legal next card while
preserving the board. Continue accepts the selection. Cancel leaves it unchanged.

**Behavior:** validate board/ranges/pot/stacks and at least one size before
launching. Carry action-conditioned exact combos, pot and remaining stacks into
later streets. A solve models future play but exports the current street;
selecting the next card triggers a new solve. Existing street settings are fixed;
changing settings affects the next solve. The solver has no GUI time deadline.

Low memory starts off on a normal launch. Enabling it compresses future river
averages in RAM. Learning regrets and the selected river stay at full precision.
EVs and stopping iterations can change. The setting follows the next street
and survives budget retries. Each saved street restores its own selection.
The RAM budget stays independent. Normal and compact solves use separate
cache identities.

Threads sets how many processor cores the next solve may use. It defaults to 8,
or every core on a smaller Mac, and is remembered for this Mac. It never changes
a strategy, so it is not saved with a solve or part of its cache identity.

**Stop / errors:** Stop now requests the current iteration's completion and keeps
its strategy. Cancelling a visible preview offers to stop and save first.
Discard terminates the run and restores the prior street or setup.
Failed or cancelled replacements leave the previous solve available. RAM retry resubmits
the same request with an explicitly increased budget. Failed next-street solves
retain the previous street for retry. A partial preview is never a saved strategy.

**Persistence:** successful exports are immutable packages; a new street is linked
to the same saved hand. Matching inputs can reuse a cached export.
**Implementation:** [Postflop](../Sources/Postflop.swift), [Solver](../Sources/Solver.swift),
[SolveCache](../Sources/SolveCache.swift), [Desktop](../Sources/Desktop.swift).
**Verification:** [flow-smoke](../tests/flow-smoke.swift), [solver-budget](../tests/solver-budget.swift),
[solve-cache](../tests/solve-cache.swift), [solver-preview](../tests/solver-preview.py),
[river storage](../tests/solver-river-storage.py), [solving engine](../tests/solver-flat.py), [commands](../tests/command-routing.swift),
[card picker and solve exits](../tests/solve-exit.swift).

### F05 — Navigate decisions and branches

**Purpose:** revisit any actual decision with the correct reach and chips.

**Entry points:** an action tile or street heading/button in history.

**Behavior:** the history panel keeps its full height from the first decision.
Preflop is always visible and returns to the first decision on every click.
For standalone spots it opens the first decision under the current game settings.
Exploring a new preflop line, adjusting Game or applying ranges leaves the last
solve intact. Returning to a solved street restores its original game and ranges.

The acting seat appears in a square badge tinted from the window
background, with the pot in BB beside it. Seat labels share a tall letter height.
Wider labels compress horizontally to fit. History uses the same badges with
shades drawn from each action tile. Selecting an action tile excludes that
action and replays the preceding history. Preflop reconstructs the decision
using the saved player profiles and
source library; postflop replays the archived street tree. Pot, commitments,
remaining stacks and conditioned ranges follow the restored node. Compatible
later street references survive a rewind. Different subsequent actions can form
another solved branch in the same hand record.

**Cancel / unsaved:** navigation is blocked while solving. Changed preflop range
edits offer Save / Discard / Cancel before rewinding; the requested node is
restored only after successful save or explicit discard. Old packages without preflop decision metadata cannot recreate those
preflop nodes. Automatic fold tiles report that they have no decision.

**Persistence:** Save solve, Save on exit or a later postflop action persists
a rewound postflop decision. Exploring preflop keeps the prior solve's cursor. Discard on exit leaves the last saved cursor in place.
There is no general forward-history browser or undo/redo stack yet.

**Implementation:** [rewind / history UI](../Sources/Desktop.swift),
[Preflop.rewound](../Sources/Preflop.swift), [Postflop replay](../Sources/Postflop.swift),
[HandStudy](../Sources/SolveCache.swift).
**Verification:** [hand-studies](../tests/hand-studies.swift),
[history-layout](../tests/history-layout.swift), [study-controller](../tests/study-controller.swift).

### F06 — Save and load full hands

**Purpose:** reopen a complete study context across app launches.

**Entry points:** Load solve at the upper right, with Save solve alongside it in postflop.

**Behavior:** Save solve names or renames the current hand record. Saving an
already active solve updates its identity; it does not make a copy. Load solve
filters by table size, then preflop/postflop, then item. Bundled GTO/manual starts
are separate from saved full hands. Individual range presets belong in Load range.

**Automatic saving:** the first archived street creates a hand record. Subsequent
streets and actions update that hand. A preset is written through Save range.

**Leaving a solve:** close, quit, submitting a new starting board or loading
a replacement solve offers Save / Discard / Cancel for a new or changed solve.
Browsing setups and starting a new preflop line keep the last solve available.
The new solve only takes its place after a successful load or run.
An unchanged saved solve needs no prompt. Save during a run requests a
completed result before asking for a name. Only a successful save or explicit
Discard allows the exit. Discard leaves existing automatic records intact.

**Cancel / errors:** canceling the name/browser leaves the hand unchanged.
Loading verifies strategy packages and their request-specific inputs. Legacy
street imports retain known ancestry without inventing missing preflop settings.
A storage failure is reported; it must not be presented as a successful save.

**Persistence:** [hand-studies / strategy packages](solve-cache.md). Full hands
embed manual profiles; replay of unmodified imported preflop decisions still
depends on the bundled chart library. Standalone unsolved setup is not a general
board-and-form snapshot; the pre-solve Save behavior needs refinement (D03).

**Implementation:** [HandStudyStore / SolveCache](../Sources/SolveCache.swift),
[SolveLibraryView](../Sources/SolveLibraryView.swift), [Desktop](../Sources/Desktop.swift).
**Verification:** [solve-cache](../tests/solve-cache.swift),
[hand-studies](../tests/hand-studies.swift), [study-controller](../tests/study-controller.swift),
[solve exits](../tests/solve-exit.swift).

### F07 — Inspect hand and suit frequencies

**Purpose:** compare aggregate hand-class strategy with exact combinations.

**Entry points:** grid selection, selected-hand ♠ disclosure, combo hover.

**Behavior:** preflop uses class frequencies; postflop uses exact combo vectors
and reach-weighted class totals. Blocked, unreachable and missing-data cells are
distinct from Fold. Changing selection/action refreshes expanded details.

**Cancel / persistence:** selecting a hand or toggling suits does not change the
strategy or create a preset. Selection/disclosure is transient UI state.
**Implementation:** [Chart](../Sources/Core.swift), [SuitBreakdown](../Sources/SuitBreakdown.swift),
[FrequencyView / Grid](../Sources/Desktop.swift).
**Verification:** [suit-combos](../tests/suit-combos.swift), [grid-rendering](../tests/grid-rendering.swift).

### F08 — Lock postflop decisions

From flop or standalone setup, choose Set node locks to browse the current
street's betting tree without training. Choose a decision and set one or more
hand mixes, then choose Solve with locks to train the constrained strategy.
The first solve opens at the street root. The draft uses the chosen board,
ranges and betting settings. Failed or cancelled runs keep the submitted locks
available when reopening the same setup.

At a solved decision, lock the selected hand class to a legal action distribution
totaling 100%. Every exported combo of that class follows the mix at that decision.
Either player can have multiple locks across the street tree. Applying or removing
a lock recalculates play from the street root and restores the viewed decision.
The constrained solve measures convergence against responses that respect the locks.
Saved street inputs and cache identities include the constraints. Later street
solves start with the ranges conditioned by play on the earlier street.

**Verification:** [lock setup and editing](../tests/node-lock-controller.swift), [node locking](../tests/node-locking.py), [solve cache](../tests/solve-cache.swift).

## Change discipline

1. Describe new behavior here, with feature ID and implementation status.
2. Update the command/state contract in interactions.md, including cancellation
   and unsaved-data effects. Mark undecided behavior as Proposed.
3. Implement commands through the shared command layer. Keep buttons, menus and
   keyboard entry points consistent; respect modal editor focus.
4. Update task instructions and add a meaningful behavioral regression check.
5. Change the roadmap only when the feature is actually implemented.

For a substantial design decision, add a dated entry to interactions.md's
Decisions table. Keep code mechanics in architecture.md and storage details in
solve-cache.md rather than copying them into every feature entry.
