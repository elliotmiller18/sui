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
| Header left | Game and Range in play. During preflop range editing, Use range, Save range after edits and Discard changes take the place of Range. Cancel and Stop now during a run |
| Header right | Save solve in postflop, followed by Load solve |
| Game popover | Rake preset, table size and Preflop / Postflop |
| Range button | Load range and Edit range in play. Save range when an applied range needs saving |
| Load range browser | Left category tree and right filters for rake, table size and position. The full selected preset name appears below the list |
| Hand status | Board cards, a square badge shaded from the window color for the acting seat, and the pot in BB to its right |
| Hand history | Always expanded, with Preflop, available solved streets and horizontally scrolling action tiles with square seat badges shaded from the underlying action colors |
| Main grid | Current strategy and selected hand. Preflop mixes run left to right as raise/all-in, call/limp/check, fold |
| Inspector | Actions, whole-range mix, selected-hand mix and optional suit details |
| Sui menu | Quit Sui |
| File menu | Save solve, Load solve, Game |
| Edit menu | Undo, Redo, then native Cut, Copy, Paste, Select All; text fields retain their own editing history |
| Range menu | Edit range, Save range, Load range, Discard changes |
| Navigate menu | Preflop, Flop, Turn, River |
| Solve menu | Board/card selection, Low memory, node locks, Solve spot, Stop now, Cancel solve |
| View menu | Suit combinations |

Menus keep unavailable commands visible but disabled. Preflop range editing
shows the direct controls in the header. The Range menu and its keyboard
shortcuts remain available. In postflop, opening the player editor through
Load range shows preset loading controls. Changing labels must preserve command IDs.
The dynamic Cancel button dispatches `solver.cancel`, not `range.edit`.

## Command contract

All app-owned menu actions and matching workspace buttons dispatch through
`SuiCommands.execute`. It rechecks availability even if the caller holds an old
button/menu reference. Standard text editing remains on the responder chain.
A sheet or in-window overlay blocks background workspace commands. Modal controls
use their local validation and callbacks.

⌘S and ⌘O follow the active editor. While editing a preflop range, the Range
menu owns these keys. Outside editing, the File menu owns Load solve and
postflop Save solve. Only one save/load pair is
assigned at a time. Modal editors own their local operations and block background
commands. ⌘Z/⇧⌘Z undo/redo range edits, or native text edits when a text field
owns focus. Other workspace commands have no shortcut assigned.

| ID | Visible label / menu | Button or other entry point | Available when | Feature |
| --- | --- | --- | --- | --- |
| `edit.undo` | Edit → Undo | ⌘Z | Active range editor has an edit to undo, or focused editable text has native undo | F02, F03 |
| `edit.redo` | Edit → Redo | ⇧⌘Z | Active range editor has an edit to redo, or focused editable text has native redo | F02, F03 |
| `solve.save` | File → Save solve | Upper-right Save solve | Idle in postflop | F06 |
| `game.options` | File → Game | Header Game | Idle outside modal UI and pending range exits | F01 |
| `solve.load` | File → Load solve | Upper-right Load solve | Idle, no modal UI. Resolve range edits before browsing and changed solves before opening a replacement strategy | F06 |
| `range.edit` | Range → Edit range | Header Range → Edit range | Idle, range store available, editable preflop or postflop setup/hand | F02, F03 |
| `range.use` | Range → Use range | Workspace Use range | Preflop range editing. Keeps changed mixes in play and flags them for a later preset save | F02 |
| `range.save` | Range → Save range | Editor after changes or header Range for an applied unsaved range | Idle with a changed draft or an applied unsaved range | F02 |
| `range.load` | Range → Load range | Header Range → Load range in play | Idle with an editable preflop or postflop context. Preflop opens at the current rake, table size, and acting seat | F02 |
| `range.discard` | Range → Discard changes | Workspace Discard changes | Preflop range editing; no modal UI | F02 |
| `history.preflop` | Navigate → Preflop | Preflop street button/heading | Idle, including the first decision. Resolve draft edits before rewinding | F05 |
| `history.flop` | Navigate → Flop | Flop street button/heading | Idle; a saved/session flop strategy exists | F05 |
| `history.turn` | Navigate → Turn | Turn street button/heading | Idle; a saved/session turn strategy exists | F05 |
| `history.river` | Navigate → River | River street button/heading | Idle; a saved/session river strategy exists | F05 |
| `board.choose` | Solve → Choose board… | Standalone Choose board… | Idle, standalone postflop setup visible | F01, F04 |
| `board.flop` | Solve → Choose flop… | Choose flop… | Idle; preflop handoff exists | F04 |
| `board.next` | Solve → Choose next card… | Choose turn… / Choose river… | Idle; current street needs a card | F04 |
| `solver.lowmemory` | Solve → Low memory | Checkbox beside RAM budget | Idle with postflop solver settings visible. Checked when enabled for the next solve | F04 |
| `solver.start` | Solve → Solve spot | Standalone Solve spot | Idle, standalone postflop setup visible; input validated on submission | F04 |
| `solver.preparelocks` | Solve → Set node locks… | Standalone setup or flop handoff | Idle in flop handoff or standalone setup. Validates inputs before preparing the tree | F08 |
| `solver.lock` | Solve → Lock selected hand… | Selected-hand Lock hand… / Edit lock… | Idle, selected hand has reach at a solved postflop decision | F08 |
| `solver.unlock` | Solve → Unlock selected hand | Selected-hand Unlock | Idle, selected hand has a lock at this decision | F08 |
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
| ⌘S / ⌘O | Viewing a hand | Save solve in postflop / Load solve |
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
| Street heading | Left-click | Preflop returns to the first decision. Other headings restore the start of the solved street |
| Dice in card picker | Click | Reroll the draft flop or choose one eligible turn or river |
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
| Edit saved preset / Save a copy choice, on Save range only | Select save target / independent identity; loading never prompts | Cancel preserves the current draft |
| Load range | Resolve actual unsaved edits, then open the browser at the current preflop position category. Load copies/remaps mixes to the active seat and returns to play with no library write | Cancel leaves the currently applied range unchanged |
| Show default ranges | Toggle bundled charts and blank manual ranges in the selected category. Preserve a saved selection and clear a hidden default selection | Each browser opens with the toggle off |
| Per-hand percentage editor | Apply or ⌘S updates outer range draft | Changed values offer Save / Discard / Cancel; Save applies them, invalid values remain open |
| Use range | Keep the current range in the hand and leave editing. Actual edits enable Save range under Range | Discard changes restores the entry snapshot |
| Save range name editor | Successful store write, then leave edit mode | Cancel stays in edit mode; write failure stays in dialog |
| Starting-player weight editor | Apply replaces starting ranges | Changed values offer Save / Discard / Cancel; Save stores each changed player's preset before applying and leaving |
| Save preset from weight editor | Successful preset write | A later Cancel of the weight editor does not delete that preset |
| Save solve name editor | Successful full-hand record write resumes a pending exit | Cancel aborts the exit. Failed writes keep the editor open for retry |
| Load solve browser | Successful validation and opening | Close/Escape leaves current hand unchanged |
| Card picker | Continue submits a valid selection | Cancel keeps prior setup; Continue can start a solve |
| Dice in the picker | Reroll locally on each street, including in flop lock setup. Continue accepts the selection | Cancel keeps the previous board |
| RAM retry sheet | Explicitly increased budget + same request | Cancel keeps setup available to adjust |
| Low memory | Toggle for the next solve. The RAM budget and completed strategies stay unchanged | A cancelled retry retains the selection |
| Threads | Choose 1 to this Mac's core count for the next solve. Remembered at once | Loading a solve or changing street keeps the current choice |

Opening an overlay transfers focus into it and blocks workspace commands.
Dismissing it refreshes command availability against the restored workspace.
The loading/saving code must finish successfully before the UI dismisses a dialog.

## State transitions that need explicit handling

| Trigger | Implemented behavior | Design status |
| --- | --- | --- |
| Change rake/table/mode | Resolve changed range edits and retain the last solve. Cancel restores the previous selector value. Unavailable while solving | Implemented |
| Close, quit, start a replacement solve or load a different solve | Offer Save / Discard / Cancel for a new or changed solve. Leave unchanged saved hands alone | Implemented, D11 |
| Close or quit while solving | Save finishes the iteration and waits for a named save. Cancel keeps the run active. Discard allows exit | Implemented, D11 |
| Load another solve during preflop editing | Offer Save / Discard / Cancel before opening the browser | Implemented |
| Close window / Quit during range editing | Offer Save / Discard / Cancel; wait for all successful saves; Cancel or failed/cancelled naming keeps the window/app open | Implemented |
| Set node locks before solving | Browse decisions and enter hand mixes. Solve with locks submits the configured street and its locks | Cancel in the editor discards the local edits. Cancelling or failing a submitted run restores setup and keeps those locks available |
| Cancel node lock editor | Discard entered percentages and return to the decision | Implemented |
| Apply or remove a node lock | Re-solve with the original street settings and return to the decision. Failure or cancellation restores the previous strategy | Implemented |
| Cancel running solver | Once a preview appears, offer Save / Discard / Cancel. Save finishes the run and keeps the result open. Discard or cancellation before preview returns to the prior street or setup | Implemented |
| Stop now | Finish current iteration and keep completed strategy | Implemented |
| Rewind while editing / solving | Changed range edits offer Save / Discard / Cancel; blocked while solving | Implemented |
| Rewind postflop, then quit | Save keeps the new decision. Discard retains the previous saved cursor | Implemented, D04 |
| Save an active named solve | Update/rename the same hand record | Implemented; no Save As / duplicate command |
| Save standalone setup before solving | Not a complete board/form snapshot | Known gap, D03 |
| Escape starting-range editor | Changed values offer Save / Discard / Cancel; Save handles both changed players, not just the selected one | Implemented |

## Decisions

Keep decisions here instead of hiding unresolved choices in feature prose.
A proposal becomes Implemented only after code and verification exist.

| ID | Status | Decision | Recommendation / current behavior |
| --- | --- | --- | --- |
| D01 | Implemented; accepted 2026-11-18 | ⌘S/⌘O follow the active editor | Range save/load during preflop editing. Outside editing, Load solve is available and Save solve is postflop only. Modal editors own local operations and text focus. |
| D02 | Implemented; accepted 2026-11-18 | Offer Save / Discard / Cancel before leaving changed range edits | Covers load, rake/table/mode, history, modal cancellation, window close and quit. Resume only after save success or explicit discard; cancellation/failure retains the draft. |
| D03 | Open follow-up | What does Save solve mean for a standalone setup that has not been solved? | Recommend saving exact board, fields and settings as a draft setup, separate from a completed strategy. Current format needs extension. |
| D04 | Implemented | Preserve a rewound postflop cursor by choice | Save solve, Save on exit or a subsequent action persists it. Viewing alone leaves the saved cursor unchanged. |
| D05 | Established | UI calls a saved full hand a solve; internal model remains HandStudy | Keep Save solve / Load solve and the existing storage type. |
| D06 | Implemented; updated 2026-12-08 | One header row | Game and Range open their controls under the button. Load solve is always in the header. Save solve appears in postflop. |
| D07 | Implemented; updated 2026-12-09 | Range browser categories and sorting | Left tree and right filters cover rake, table size and position. The browser starts at the acting seat's category and shows all its decisions. Opponent actor and action tags are internal. Selecting a row reveals its full preset name. Source position never limits destination use. |
| D10 | Implemented 2026-12-08 | First-solve locks | The setup editor builds the selected street only. The first training run starts with the submitted locks and opens at the root. |
| D09 | Implemented 2026-12-08 | Deferred preset save | Use range keeps edited mixes available for later preset saving. Duplicate detection compares decision keys and action mixes across library categories. |
| D08 | Implemented 2026-12-08 | Lock scope | Apply one action mix to the selected hand class at the current postflop decision. Each street stores its own locks. |
| D11 | Implemented | Protect solve exits | Offer to name or update a changed solve even after automatic saving. Discard skips explicit saving and leaves previous records intact. Resolve range drafts first. |
| D12 | Implemented | Keep the last solve available | Repeated Preflop clicks, new preflop actions, setup changes and cancelled or failed replacements preserve the solved streets. A successful new or loaded strategy replaces the previous one. |
| D13 | Implemented 2026-12-22 | Thread count | A picker beside Re-raises, default 8. A preference for this Mac rather than a solve setting, because results do not depend on it. Like Re-raises, it has no command ID. |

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
  keeps the range in play. Navigation commands resolve an open draft through
  the exit guard.
- Keep poker actions and destructive operations without shortcuts until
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
