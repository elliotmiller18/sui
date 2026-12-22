# Using Sui

Build and launch with `./scripts/build.sh` then `open Sui.app`.
For behavior definitions and current limitations, see [Product](product.md).
For every menu, gesture and shortcut, see [Interactions](interactions.md).
The [CLI reference](cli.md) covers terminal commands.

## Start a hand

1. Open **Game** and choose **Preflop** and a table size from 2–9 players.
2. Choose **NL50**, **NL500** or **Unraked** from **Game**.
3. Select an action in the inspector to advance the hand.
   Preflop mixes show raises first, any call, limp or check next, and fold on the right.

NL500 charts are six-player only. Unraked has no bundled GTO chart: decisions
start at fold, or check when free, until you edit/load mixes. Imported chart
settings and provenance are available in tooltips and the [source notes](../assets/solver/preflop/README.md).
Changing the table, mode or rake starts a new flow. Changed range edits offer
**Save / Discard / Cancel** first; Cancel keeps the previous selection and hand.

## Create or change a player's range

1. At that player's decision, choose **Range → Edit range**. The header shows
   **Use range** and **Discard changes** while editing.
2. Drag a rectangle to select a group. **Shift-click** adds a hand;
   **Shift-drag** adds another rectangle without clearing earlier sections.
3. Left-click any selected hand to cycle the whole group to that hand's next legal
   action, or right-click / Control-click to edit the group's percentages. Raise,
   Fold and the applicable Limp/Call/Check must total 100%.
4. After changing mixes, click **Save range** in the editor to name the preset.
   To play with the edits now, choose **Use range**. Choose **Range → Save range**
   any time the hand is using an unsaved range. If an identical preset exists,
   Sui displays its name.

The percentage dialog lists the selected hands as compact ranges, such as
`AKs–ATs, AQo–A9o, AA–TT`. Its title shrinks and wraps without resizing the dialog;
very long selections scroll inside the title area. Applying percentages updates
every selected hand. Press **Escape** while the grid is focused to deselect.
Clicking outside a multi-hand group clears it without editing the clicked hand.
Click again to edit a single hand; dragging still selects a new rectangle.

Use **⌘Z** to undo a batch and **⇧⌘Z** to redo it, or choose **Edit → Undo/Redo**.
These affect range edits, not the hand's betting history. While typing, they undo
text instead. Saving or discarding the range ends that edit history.

**Discard changes** restores the range from before editing. A changed percentage
dialog offers Save / Discard / Cancel when closed; Save applies it to the outer
draft. Cancelling a name dialog keeps the range editor open. Other players'
presets stay independent. Use history to return to another player's decision.

## Load a range from another table or player

1. Choose **Range → Load range**. The browser starts with saved presets for the
   current rake, table size, and acting seat. Turn on **Show default ranges**
   to include bundled charts and blank manual ranges.
2. Browse rake → table size → position on the left. Select a parent to browse
   all its descendants, or use the three
   filters above the list to combine criteria. **Any** clears a filter.
3. Click a column header to sort. Select a row to reveal the full preset name
   below the list. Choose **Load**, or double-click the row.
4. Loading applies the range and returns to play without saving a copy. To change
   it, choose **Edit range**. **Save range** appears after actual mix edits; saving
   asks whether to update its source (**Edit range**) or **Save a copy**.

Position organizes the library; it does not restrict the destination seat.
Reusing an unchanged preset does not create another saved range.
The destination hand keeps its table size. Loading an 8-max source into a 9-max
hand copies that decision's mixes; it does not turn them into a separately solved
9-max strategy. Bundled GTO data is never overwritten. Unraked offers a blank
manual baseline and saved presets, not an unlabeled raked GTO substitute.

## Reach and solve the flop

1. Continue preflop until two players remain with chips behind.
2. If needed, choose **Edit range** to adjust the remaining players' starting
   ranges independently. Rectangle/Shift selection works here too; click to toggle
   the group, right-click for percentages, or use Set to give the group one weight.
   Undo/redo is local to this editor. Choose **Apply** when finished.
3. Choose bet sizes, re-raise limit and RAM budget.
4. Open **Choose flop…**. Pick three cards or click the dice to deal a flop.
   Click the dice again to reroll. **Continue** starts the solve.
   **Cancel** keeps the previous selection.

In **Choose turn…** and **Choose river…**, the dice pick one available card.
Review the card before clicking **Continue**.

Saving a preset is separate from **Apply**. Closing changed starting ranges offers
Save / Discard / Cancel. Save asks for each changed player's preset name before
applying and leaving; Discard leaves the hand's ranges unchanged. A preset already
saved explicitly is not undone by cancelling a later save. Exact-combo starting ranges cannot be flattened through this class
editor; Sui reports that limitation and retains the original weights.

Pot, remaining stacks, seat order and ranges carry forward from preflop. Postflop
is currently heads-up and no-rake under every preflop rake preset.

## Start a standalone postflop spot

1. Select **Game → Postflop**.
2. Open **Choose board…** and select 3–5 cards or click the dice to draw
   a flop. Rerolling clears any turn and river in the picker. You can add them
   again before clicking **Continue**.
3. Enter the pot and effective **remaining** stack in BB.
4. Enter OOP and IP ranges, such as `AA,AKs:0.5`, or choose range files with **File…**.
   **Edit range** also opens the player-weight editor.
5. Select solver settings and choose **Solve spot**.

## Choose solver settings

| Setting | Use |
| --- | --- |
| Bet sizes · pot | Select any of 1/4, 1/3, 2/3, 3/4, 1.5x, 3x, All-in. At least one is required; defaults are 1/3 and 1.5x. |
| Re-raises / street | 0, 1 or 2 raises after the opening bet. Default 2 means bet → raise → reraise, then call/fold. |
| Threads | Processor cores for the next solve. Defaults to 8, or all cores on a smaller Mac. Lower it to keep other apps responsive. Results are the same either way. |
| RAM budget (GiB) | Budget for estimated strategy-array RAM; other allocations can raise total memory use. |
| Low memory | Check beside RAM budget or choose **Solve → Low memory** to compress future river averages in RAM. Solves can take longer and EVs and convergence can change slightly. A selected river uses full precision. |

Settings affect the next solve. Already solved decisions retain their settings.
Larger trees need more time and memory. If an estimate exceeds the RAM budget,
choose **Cancel** to adjust setup, or explicitly raise the budget and retry.

## Continue through turn and river

1. Inspect or choose actions in the solved street.
2. When betting closes, adjust settings if needed and choose **Choose turn…**
   or **Choose river…**.
3. Select a compatible card and **Continue** to solve the next street.

Sui uses the action-conditioned exact combinations, current pot and remaining
stacks. Board cards cannot be reused. A new street is solved rather than assumed
to match the previous tree's future strategy. A failed next-street solve leaves
the prior street available to retry.

Folds, called all-ins and completed river betting end the decision flow. Sui does
not deal private cards or choose a showdown winner.

## Stop or cancel a running solve

- **Stop now** finishes the current iteration and keeps its completed strategy.
- **Cancel** offers to save once a preview appears. Choose **Save** to finish
  the iteration and name the result, or **Discard** to abandon the run.
  Cancelling before a preview abandons the run immediately. Sui returns to
  the prior street or setup. An earlier solve remains available.

Progress shows iterations, elapsed time and the latest measured exploitability,
not a predicted completion time. There is no default GUI time limit. Partial
preview grids are not saved strategies. A 200-iteration finish is not a guarantee
that the requested accuracy was reached.

## Rewind a decision

- Click an **action tile** to return to the decision before that action, including
  a raise/reraise within preflop, flop or turn.
- Click **Preflop** at any time between runs to play from the first decision.
  Repeat as often as you like. The history panel stays open even when empty.
- Click **Flop**, **Turn** or **River** to return to a solved street with its
  original game and ranges. The same commands are in **Navigate**.
- Scroll horizontally to inspect long histories.

The highlighted seat tile shows who acts next, with the pot in BB beside it.
History uses the same seat tiles on each action. Pot, remaining stacks and reach
are restored with the node. Automatic folds do
not have their own decision. Older imported saves may lack enough metadata for
preflop rewind. A rewind is not an Undo of a saved preset.

Exploring another preflop line leaves your previous solve intact. After a
postflop rewind, **Save solve**, a subsequent action or **Save** on exit keeps
the new decision. **Discard** on exit leaves the
previously saved decision in place.

## Save and reopen a full hand

1. In postflop, choose **Save solve** at the upper right and enter a name.
2. Later, choose **Load solve** → table size → **Preflop** or **Postflop** → saved item.
3. Use history or **Navigate → Flop** to return to earlier solved decisions.

A save contains the hand context and links its street strategies. Saving again
updates/renames that same hand; there is no Save As command yet. The first
successfully archived street creates an automatic hand record, and later streets
and actions update it.
Range presets still require their separate **Save range** operation.

Sui offers **Save / Discard / Cancel** before you close the window, quit,
start a replacement solve or load another solve if the current solve has
changed. Changing settings, editing starting ranges or browsing **Load solve**
keeps the last solve available. A replacement takes over only when it succeeds.

- **Save** finishes a running iteration if needed, then asks for a solve name.
  The pending action waits for a successful save.
- **Discard** continues without naming or updating the solve. Existing
  automatic records remain available.
- **Cancel** keeps the hand open. Cancelling the name dialog also stops the exit.

**Import solve…** in the Load solve browser copies a completed folder containing
`setup.json` and `result.json`. It preserves any known earlier-street links.
Missing preflop decision metadata cannot be recovered from a standalone street.

Do not treat Save solve before a standalone solve as a complete board/form draft
save; that behavior is still being designed. See [D03](interactions.md#decisions).
Storage locations and cache reuse rules are in [Saved data](solve-cache.md).

## Inspect a hand's suit combinations

Select a grid hand, then click **♠**, or use **View → Suit combinations**.
Hover a combination for its frequencies or unavailable reason. Preflop libraries
share class frequencies across suits; postflop details use exact combo strategy.
Blocked or unreachable hands are gray and are not equivalent to Fold.

## Menus and keyboard

**File**, **Range**, **Navigate**, **Solve** and **View** expose workspace commands
and disable actions unavailable in the current state. Standard text editing uses
⌘X / ⌘C / ⌘V / ⌘A; ⌘Q quits. Return submits supported local editor dialogs;
Escape clears a focused range grid's selection first; otherwise it closes the top
overlay, prompting for changed range values. **⌘S / ⌘O**
means **Save range / Load range** while editing a preflop range. Outside editing,
⌘O opens **Load solve**, and ⌘S opens **Save solve** in postflop. Inside a name or percentage dialog, ⌘S saves/applies that
dialog; inside the player-range editor, ⌘S/⌘O saves/loads its selected player's
preset. Background commands never receive these keys through a modal editor. See the [full input reference](interactions.md#keyboard-and-pointer-reference).

Leaving changed range edits—through navigation, configuration, window
close or quit—offers **Save / Discard / Cancel**. The requested action waits for a
successful save. Cancel, cancelled naming, or a failed write keeps the edits open.
See [the exit rules](interactions.md#save-and-exit-ordering).

## Set locks before the first postflop solve

1. In flop handoff or standalone postflop setup, choose the bet sizes and raise limit.
2. Click **Set node locks…**. In a flop handoff, select the flop when prompted.
3. Follow **Next decision…** to the acting player you want to lock. Select a
   hand class, click **Lock hand…**, and enter percentages totaling 100%.
4. Add any other locks, then choose **Solve with locks**. The solved strategy
   opens at the start of the street.

## Lock a postflop hand

1. Open a solved postflop decision and select a hand in the grid.
2. Click **Lock hand…** in the inspector, or choose **Solve → Lock selected hand…**. Set the action percentages to total 100% and choose **Lock and re-solve**.
3. Inspect the updated strategy at the same decision. Repeat for other hands or decisions on the street.
4. To release a lock, select that hand at its decision and choose **Solve → Unlock selected hand**. This also re-solves the street.

**Node locked** identifies a constrained street. Save and load the hand using the usual solve controls.
