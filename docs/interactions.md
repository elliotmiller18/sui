# Interaction reference

The [product guide](product.md) defines features and persistence. This document
owns commands, locations, input behavior, modal boundaries and design decisions.
[Commands.swift](../Sources/Commands.swift) is the app-owned command catalog;
[Desktop](../Sources/Desktop.swift) supplies state checks and handlers.

**Implemented** describes shipped source behavior. **Proposed** requires a design
decision and implementation; it must not appear as an existing shortcut in Usage.

## Layout and menu ownership

| Surface | Contents |
| --- | --- |
| Upper left | Rake preset, then Save range only after actual range edits |
| Upper right | Save solve, then Load solve |
| Workspace controls | Setup mode/table; Edit range / Use range then Load range; Discard changes during editing; Cancel / Stop now during a run |
| Hand history | Street navigation and horizontally scrolling action tiles |
| Main grid | Current strategy and selected hand. Preflop mixes run left to right as raise/all-in, call/limp/check, fold |
| Inspector | Actions, whole-range mix, selected-hand mix and optional suit details |
| Sui menu | Quit Sui |
| File menu | Save solve, Load solve, New hand |
| Edit menu | Undo, Redo, then native Cut, Copy, Paste, Select All; text fields retain their own editing history |
| Range menu | Edit range, Save range, Load range, Discard changes |
| Navigate menu | Preflop, Flop, Turn, River |
| Solve menu | Board/card selection, Solve spot, Stop now, Cancel solve |
| View menu | Suit combinations |

Menus keep unavailable commands visible but disabled. Load range stays beside
Edit range / Use range without requiring edit mode. Save range appears only
when strategy weights have changed. Changing labels must not change command IDs.
The dynamic Cancel button dispatches `solver.cancel`, not `range.edit`.

## Command contract

All app-owned menu actions and matching workspace buttons dispatch through
`SuiCommands.execute`. It rechecks availability even if the caller holds an old
button/menu reference. Standard text editing remains on the responder chain.
A sheet or in-window overlay blocks background workspace commands. Modal controls
use their local validation and callbacks.

⌘S and ⌘O follow the active editor. While editing a preflop range, the Range
menu owns these keys; otherwise the File menu does. Only one save/load pair is
assigned at a time. Modal editors own their local operations and block background
commands. ⌘Z/⇧⌘Z undo/redo range edits, or native text edits when a text field
owns focus. Other workspace commands have no shortcut assigned.

| ID | Visible label / menu | Button or other entry point | Available when | Feature |
| --- | --- | --- | --- | --- |
| `edit.undo` | Edit → Undo | ⌘Z | Active range editor has an edit to undo, or focused editable text has native undo | F02, F03 |
| `edit.redo` | Edit → Redo | ⇧⌘Z | Active range editor has an edit to redo, or focused editable text has native redo | F02, F03 |
| `solve.save` | File → Save solve | Upper-right Save solve | Idle; outside preflop range editing and modal UI | F06 |
| `solve.load` | File → Load solve | Upper-right Load solve | Idle; resolve unsaved range edits before loading; no modal UI | F06 |
| `hand.reset` | File → New hand | History Start, when shown | Idle; resolve unsaved range edits before reset; no modal UI | F01 |
| `range.edit` | Range → Edit range | Workspace Edit range | Idle, range store available, editable preflop or postflop setup/hand | F02, F03 |
| `range.use` | Range → Use range | Workspace Use range | Preflop range editing; unchanged loaded presets need no save; actual edits resolve Save / Discard / Cancel | F02 |
| `range.save` | Range → Save range | Beside rake; visible only after actual edits | Preflop range editing with changed strategy weights; no modal UI | F02 |
| `range.load` | Range → Load range | Beside Edit range / Use range | Idle with an editable preflop or postflop context; editing not required | F02 |
| `range.discard` | Range → Discard changes | Workspace Discard changes | Preflop range editing; no modal UI | F02 |
| `history.preflop` | Navigate → Preflop | Preflop street button/heading | Idle; completed preflop or an available flop setup | F05 |
| `history.flop` | Navigate → Flop | Flop street button/heading | Idle; a saved/session flop strategy exists | F05 |
| `history.turn` | Navigate → Turn | Turn street button/heading | Idle; a saved/session turn strategy exists | F05 |
| `history.river` | Navigate → River | River street button/heading | Idle; a saved/session river strategy exists | F05 |
| `board.choose` | Solve → Choose board… | Standalone Choose board… | Idle, standalone postflop setup visible | F01, F04 |
| `board.flop` | Solve → Choose flop… | Choose flop… | Idle; preflop handoff exists | F04 |
| `board.next` | Solve → Choose next card… | Choose turn… / Choose river… | Idle; current street needs a card | F04 |
| `solver.start` | Solve → Solve spot | Standalone Solve spot | Idle, standalone postflop setup visible; input validated on submission | F04 |
| `solver.stop` | Solve → Stop now | Stop now | Run active; finish request not already submitted | F04 |
| `solver.cancel` | Solve → Cancel solve | Cancel in workspace controls | Run active; cancellation not already pending | F04 |
| `view.suits` | View → Suit combinations | Selected-hand ♠ | A selected-hand strategy is visible; no run or modal UI | F07 |

Data-dependent actions carry arguments rather than inventing command IDs per
item: poker actions use a strategy action key; history tile rewind uses an action
index; rake/table/source selection use their stored values. They remain separate
from the fixed command menu inventory.

## Keyboard and pointer reference

### Implemented keyboard behavior

| Input | Scope | Result |
| --- | --- | --- |
| ⌘Z / ⇧⌘Z | Range editing | Undo / Redo one batch edit; focused text fields use their native history |
| ⌘S / ⌘O | Viewing a hand | Save solve / Load solve |
| ⌘S / ⌘O | Editing a preflop range | Save range / Load range |
| ⌘S | Name editor | Submit this name and save; errors remain in the dialog |
| ⌘O | Range-load picker | Load the selected source into the current range draft |
| ⌘S | Per-hand percentage editor | Apply valid percentages to the outer range draft |
| ⌘S / ⌘O | Starting-player range editor | Save the selected player's range preset / Load a range |
| ⌘Q | Application | Resolve unsaved range edits, then quit; Cancel keeps the app open |
| ⌘X / ⌘C / ⌘V / ⌘A | Focused responder | Cut / Copy / Paste / Select All where supported |
| Return | Name, percentage and range-load editors using `RangeOverlay.buttons` | Activate the local Save / Apply / Load button when valid |
| Escape | Focused range-editing grid with a selection | Clear the selection without editing weights; in an overlay, leave it open |
| Escape | In-window overlay, otherwise | Cancel/close the top overlay; changed range values offer Save / Discard / Cancel; never reset the hand |
| Tab / Shift-Tab | Native focusable controls | Move focus; name and percentage editors define local key-view order |
| Native sheet controls | Card/file pickers and alerts | Use the sheet's native default/cancel behavior; no custom global binding |

The custom grid and history strip do not yet provide arrow-key navigation or a
fully operable keyboard decision browser. Range undo/redo is separate from hand
navigation: it does not rewind betting, undo a saved preset write, or delete a
solve. Selection-only gestures do not consume undo steps. A group cycle, applied
percentage mix or weight Set is one reversible edit. Loaded presets in the
starting-player editor are also reversible; main-workspace loading returns to
play and ends its edit transaction. Undo restores
the edited selection as well as its data; a new edit clears the redo branch.
Preflop history lasts for the current edit transaction and clears on Save range
or Discard changes. The starting-player editor owns its own draft history.

### Pointer behavior

| Target | Input | Result |
| --- | --- | --- |
| Main strategy grid, viewing | Left-click | Select hand; update inspector |
| Either range-editing grid | Drag | Replace selection with the rectangle; do not modify any hand weights |
| Either range-editing grid | Shift-click | Add a hand to the selection without editing |
| Either range-editing grid | Shift-drag | Add another rectangle; preserve previously selected sections |
| Main strategy grid, preflop editing | Left-click selected hand | Cycle the entire group to the clicked hand's next legal pure action |
| Main strategy grid, preflop editing | Right-click / Control-click selected hand | Open percentages for the entire group |
| Either range-editing grid | Plain click outside selection | If a multi-hand group is selected, clear it without editing or opening percentages; a subsequent click edits a single hand |
| Starting-range grid | Left-click selected hand | Toggle the entire group's inclusion weight using the clicked hand as reference |
| Starting-range grid | Right-click / Control-click | Edit the selected group's included/unassigned percentage |
| Starting-range weight field | Set / Return | Set every selected hand to the entered 0–100% weight as one edit |
| Action tile in history | Left-click | Restore the decision before that action |
| Street heading | Left-click | Restore the saved start of that street |
| Automatic fold tile | Left-click | Report that no independent decision exists; preserve current hand |
| History strip | Horizontal scroll | Inspect overflow; newly appended actions follow the end |
| Selected-hand ♠ | Click | Toggle suit combinations |
| Combo cell | Hover | Show its exact frequencies or unavailable reason |

### Group percentage editor

The title is the exact selected set, compacted into contiguous rank/kicker runs,
for example `AKs–ATs, AQo–A9o, AA–TT`. Suited, offsuit and pair runs stay separate;
gaps never imply unselected hands. Mixed groups initially show their
combination-weighted mean, and Apply gives every selected hand the entered mix.

The title reuses the former heading-plus-gap height. It shrinks and wraps inside
that fixed viewport; unusually long selections can scroll there. The dialog,
pie, fields and surrounding spacing do not resize with selection length.

## Editing and modal transitions

| Operation | Commit boundary | Cancel / close result |
| --- | --- | --- |
| Enter preflop Edit range | Take rollback snapshot and prepared baseline; changes are a draft | Discard changes restores the snapshot; entering without actual edits does not trigger an exit prompt |
| Edit saved preset / New range choice, on Save range only | Select save target / independent identity; loading never prompts | Cancel preserves the current draft |
| Load range | Resolve actual unsaved edits, then browse; Load copies/remaps mixes to the active seat and returns to play with no library write | Cancel leaves the currently applied range unchanged |
| Per-hand percentage editor | Apply or ⌘S updates outer range draft | Changed values offer Save / Discard / Cancel; Save applies them, invalid values remain open |
| Use range | Keep the current range in the hand and leave editing; unchanged imports require no preset write | Actual edits offer Save / Discard / Cancel |
| Save range name editor | Successful store write, then leave edit mode | Cancel stays in edit mode; write failure stays in dialog |
| Starting-player weight editor | Apply replaces starting ranges | Changed values offer Save / Discard / Cancel; Save stores each changed player's preset before applying and leaving |
| Save preset from weight editor | Successful preset write | A later Cancel of the weight editor does not delete that preset |
| Save solve name editor | Successful full-hand record write | Cancel leaves prior saved record unchanged |
| Load solve browser | Successful validation and opening | Close/Escape leaves current hand unchanged |
| Card picker | Continue submits a valid selection | Cancel keeps prior setup; Continue can start a solve |
| RAM retry sheet | Explicitly increased budget + same request | Cancel keeps setup available to adjust |

Opening an overlay transfers focus into it and blocks workspace commands.
Dismissing it refreshes command availability against the restored workspace.
The loading/saving code must finish successfully before the UI dismisses a dialog.

## State transitions that need explicit handling

| Trigger | Implemented behavior | Design status |
| --- | --- | --- |
| Change rake/table/mode | New flow; changed range edits offer Save / Discard / Cancel; Cancel restores the previous selector value; unavailable while solving | Implemented |
| Load another solve during preflop editing | Offer Save / Discard / Cancel before opening the browser | Implemented |
| Reset during preflop editing | Offer Save / Discard / Cancel before reset | Implemented |
| Close window / Quit during range editing | Offer Save / Discard / Cancel; wait for all successful saves; Cancel or failed/cancelled naming keeps the window/app open | Implemented |
| Cancel running solver | Terminate, discard unfinished result, then reset | Implemented |
| Stop now | Finish current iteration and keep completed strategy | Implemented |
| Rewind while editing / solving | Changed range edits offer Save / Discard / Cancel; blocked while solving | Implemented |
| Rewind, then quit without another action/save | Reopen last saved cursor, not necessarily viewed cursor | Implemented; D04 |
| Save an active named solve | Update/rename the same hand record | Implemented; no Save As / duplicate command |
| Save standalone setup before solving | Not a complete board/form snapshot | Known gap, D03 |
| Escape starting-range editor | Changed values offer Save / Discard / Cancel; Save handles both changed players, not just the selected one | Implemented |

## Decisions

Keep decisions here instead of hiding unresolved choices in feature prose.
A proposal becomes Implemented only after code and verification exist.

| ID | Status | Decision | Recommendation / current behavior |
| --- | --- | --- | --- |
| D01 | Implemented; accepted 2026-11-18 | ⌘S/⌘O follow the active editor | Range save/load during preflop editing, solve save/load otherwise; modal editors own local operations and text focus. |
| D02 | Implemented; accepted 2026-11-18 | Offer Save / Discard / Cancel before leaving changed range edits | Covers reset/load, rake/table/mode, history, modal cancellation, window close and quit. Resume only after save success or explicit discard; cancellation/failure retains the draft. |
| D03 | Open follow-up | What does Save solve mean for a standalone setup that has not been solved? | Recommend saving exact board, fields and settings as a draft setup, separate from a completed strategy. Current format needs extension. |
| D04 | Open follow-up | Should viewing a rewind automatically persist the cursor? | Recommend deciding separately from strategy/preset saving; currently only Save solve or a subsequent action persists it. |
| D05 | Established | UI calls a saved full hand a solve; internal model remains HandStudy | Keep Save solve / Load solve and the existing storage type. |
| D06 | Implemented; updated 2026-11-19 | Load range beside Edit range without requiring editing; Save range only after strategy edits | Save remains beside rake; solve save/load remains on the right. |
| D07 | Implemented; 2026-11-19 | Range browser categories and sorting | Left tree: rake → table size → position. Right table: sortable name, rake, table size, position and creation date. Parent categories include descendants; source position never limits destination use. |

### Save and exit ordering

- A save prompt does not itself authorize continuing. Naming and the write must
  complete successfully before the original navigation/close/quit action resumes.
- Cancel in the exit prompt leaves editors, typed names, selectors and hand state
  untouched. Cancel in a subsequent save-name dialog aborts the pending exit and
  keeps the range draft. A failed write keeps the name dialog and draft open.
- Local percentage edits save into the outer preflop draft, then that preset is
  saved before an application/window exit completes. One exit choice coordinates
  nested editors; it does not repeatedly ask for each level.
- A starting-range exit saves all changed player presets, requesting names as
  needed. Already completed preset writes remain durable if a later name dialog
  is cancelled; the editor and remaining unsaved changes stay open.
- Entering editing, cloning a baseline, or displaying rounded source percentages
  alone is not a dirty change. An unchanged editor can close without a prompt.
- Poker action buttons remain disabled while preflop range editing; Use range
  keeps an unchanged imported range and returns to play without a library write. Navigation
  commands can instead resolve the draft through the exit guard.
- Keep reset, poker actions and destructive operations without shortcuts until
  their behavior is separately agreed and tested.

## Development checklist

For every command change:

- Add/update its stable ID and title in Commands.swift.
- Define enablement and handling in Desktop; buttons and menu items must dispatch
  through the router. Recheck state on execution, not only when building a menu.
- Preserve AppKit's text responder chain and modal ownership.
- Update this table and the relevant Fxx entry in product.md.
- Test disallowed-state no-ops, button/menu equivalence, save/cancel outcomes and
  focus/modal behavior. Run the tests affected by the behavior change.
- Update usage.md only with implemented labels, gestures and shortcuts.
