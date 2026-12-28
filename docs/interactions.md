# Interactions

Commands, input, drafts and open decisions. [Product](product.md) defines the features.

## Layout

| Surface | Contents |
| --- | --- |
| Header left | Game and Range. While editing a preflop range: Use range, Save range after changes, Discard changes. During a run: Cancel, Stop now |
| Header right | Save solve in postflop, then Load solve |
| Game popover | Rake preset, table size, Preflop / Postflop |
| Hand status | Board, a square badge for the acting seat, and the pot in BB |
| History | Preflop, solved streets and scrolling action tiles with seat badges. Always visible |
| Grid | Current strategy. Preflop mixes run raise or all-in, then call, limp or check, then fold. A postflop cell uses only the reached share of board-legal combos for its action colors |
| Inspector | Actions, range mix, selected-hand mix and suit details |

## Commands

Unavailable commands stay visible but disabled. A sheet or in-window editor blocks
every workspace command except the Undo and Redo it owns.

| ID | Visible label / menu | Button or other entry point | Available when | Feature |
| --- | --- | --- | --- | --- |
| `edit.undo` | Edit → Undo | ⌘Z | Active range editor has an edit to undo, or focused editable text has native undo | F02, F03 |
| `edit.redo` | Edit → Redo | ⇧⌘Z | Active range editor has an edit to redo, or focused editable text has native redo | F02, F03 |
| `solve.save` | File → Save solve | Upper-right Save solve | Idle in postflop. Prefills the custom name or an automatic name for the saved line | F06 |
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

Bet sizes, Re-raises, Threads and RAM budget are settings without command IDs.
Poker actions and history tiles carry their own action, so they have none either.

## Keyboard

| Input | Where | Result |
| --- | --- | --- |
| ⌘S / ⌘O | Viewing a hand | Save solve in postflop / Load solve |
| ⌘S / ⌘O | Editing a preflop range | Save range / Load range |
| ⌘S / ⌘O | Starting-range editor | Save the selected player's range / Load range where offered |
| ⌘S | Name or percentage editor | Save / Apply |
| ⌘O | Range browser | Load the selected range |
| ⌘Z / ⇧⌘Z | Range editing | Undo / Redo one edit. A focused text field uses its own history |
| Return | Name, percentage and range editors | The default button |
| Escape | Range grid with a selection | Clear the selection |
| Escape | Any other in-window editor | Close it, resolving changes first |
| ⌘Q | App | Resolve unsaved work, then quit |

Poker actions and destructive commands have no shortcuts. The grid and history have
no arrow-key navigation yet.

## Pointer

| Target | Input | Result |
| --- | --- | --- |
| Grid, viewing | Click | Select a hand |
| Grid, editing | Drag | Select a rectangle, replacing the selection |
| Grid, editing | Shift-click / Shift-drag | Add a hand / a rectangle |
| Grid, editing | Click a selected hand | Move the group to the clicked hand's next pure action. For starting ranges, include or remove the group |
| Grid, editing | Right-click or Control-click a selected hand | Edit the group's percentages |
| Grid, editing | Click outside a multi-hand group | Clear it without editing |
| History tile | Click | Return to the decision before that action. Automatic folds have none |
| Street heading | Click | First preflop decision, or the start of a solved street |
| Dice in the card picker | Click | Draw a new flop, or one legal turn or river |
| Combo cell | Hover | Exact frequencies, or why it is unavailable |

Selecting never changes weights. The percentage dialog names the exact selection in
compact runs, such as `AKs–ATs, AQo–A9o, AA–TT`. The name shrinks, wraps and scrolls
in a fixed area, so the dialog never resizes.

## Drafts

| Draft | Kept by | Leaving with changes |
| --- | --- | --- |
| Preflop range | Use range keeps it in the hand, still unsaved. Save range also writes a preset | Save / Discard / Cancel. Discard restores the range from before editing |
| Percentages | Apply, into the range draft | Save / Discard / Cancel. Save applies |
| Starting ranges | Apply, into the setup | Save / Discard / Cancel. Save writes each changed player's preset, then applies |
| Preset or solve name | A successful write | Cancel returns to the draft |
| Node lock setup | Solve with locks | Cancel discards the locks. A failed or cancelled run keeps them |
| Cards | Continue, which can start a solve | Cancel keeps the previous board |
| Solve | Save solve | Save / Discard / Cancel when closing, quitting or replacing it. Discard keeps automatic records |

- The original action continues only after a successful write or an explicit
  discard. Cancelling a name or failing a write keeps the draft and stops the exit.
- One choice covers nested drafts. Percentages save into the range before the range
  is saved.
- Presets already written stay written if a later step is cancelled.
- Opening an editor, copying a preset or showing rounded percentages is not a change.
- Loading a range never asks for a save target. Saving a loaded preset offers Edit
  range, which updates it, or Save a copy.
- Undo covers one edit and its selection. Selections add no undo steps, and saving
  or discarding ends the history.

## Open decisions

| ID | Question | Recommendation |
| --- | --- | --- |
| D03 | What should Save solve do for a standalone setup that has not been solved? | Save the exact board, fields and settings as a draft, separate from a solved strategy. The saved format needs extending |
