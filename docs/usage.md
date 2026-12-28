# Using Sui

Build with `./scripts/build.sh`, then `open Sui.app`.
[Interactions](interactions.md) lists every gesture and shortcut.

## Start a hand

1. Open **Game** and choose **Preflop**, a table size and **NL50**, **NL500** or
   **Unraked**. NL500 is six-player only. Unraked has no charts, so you supply ranges.
2. Choose actions in the inspector to advance the hand.

Tooltips and the [chart sources](../assets/solver/preflop/README.md) give each chart's
assumptions.

## Edit a range

1. At the player's decision, choose **Range → Edit range**.
2. Drag to select hands. **Shift-click** or **Shift-drag** adds more. **Escape** clears
   the selection.
3. Click a selected hand to switch the group to its next action, or right-click to set
   percentages.
4. Choose **Use range** to play with the edits, **Save range** to keep them as a preset,
   or **Discard changes**.

**⌘Z** and **⇧⌘Z** undo and redo edits. A range in play that is not saved can be saved
later with **Range → Save range**.

## Load a range

1. Choose **Range → Load range**. The browser opens at the current rake, table and seat.
2. Browse the tree or use the filters. **Show default ranges** adds bundled charts.
3. Double-click a range, or select it and choose **Load**.

A range from another table or seat can be used anywhere. To change it, choose **Edit
range**. Saving then asks whether to update the original or save a copy.

## Solve a flop

1. Play preflop until two players remain with chips behind.
2. If needed, choose **Range → Edit range** to adjust their starting ranges, then **Apply**.
3. Choose the solver settings below.
4. Open **Choose flop…**, pick three cards or click the dice, then **Continue**.

For a spot without preflop, choose **Game → Postflop**. Enter the board, the pot, the
**remaining** stack and both ranges (such as `AA,AKs:0.5`), then choose **Solve spot**.

| Setting | Use |
| --- | --- |
| Bet sizes · pot | 1/4, 1/3, 2/3, 3/4, 1.5x, 3x and All-in. Defaults to 1/3 and 1.5x |
| Re-raises / street | 0, 1 or 2 raises after the opening bet. Defaults to 2 |
| Threads | Processor cores to use. Lower it to keep other apps responsive |
| RAM budget (GiB) | Limit for the solver's strategy arrays. Other memory comes on top |
| Low memory | Uses less RAM on flops and turns. EVs can change slightly |

More sizes and raises need more time and memory. While a solve runs, **Stop now** keeps
the strategy so far, and **Cancel** offers to save it or returns to where you were.
A solve that ends after 200 iterations may not have reached the 2% target.

## Continue to the turn and river

When betting closes, adjust the settings if needed, then use **Choose turn…** or
**Choose river…**. Each street is solved when you pick its card.

## Go back

Click an action tile to return to the decision before it, or a street name to return to
its start. **Navigate** has the same streets. Your last solve stays available while you
try another preflop line.

## Save and reopen

- **Save solve** suggests a name such as `BB vs BTN, 3-bet, 4cKd7h 2s 9d` when the
  preflop pot type is known. Keep it or enter your own name. Saving again updates
  the same hand.
- **Load solve** lists hands by table size, then **Preflop** or **Postflop**.
- **Import solve…** copies a finished run folder with `setup.json` and `result.json`.

Solved streets are kept automatically even if you never name them. Range presets are
saved separately, and unsolved standalone setups are not saved.
[Saved data](solve-cache.md) covers files and reuse.

## Look at suits

In the postflop grid, gray shows the share of a hand that did not reach the
decision. The action colors show how the reached part plays.

Select a hand and click **♠** for its suit combinations. Hover one for its
frequencies. Gray combinations are blocked or unreachable, not folds.

## Lock a decision

To lock before the first solve, choose **Set node locks…** in the setup. Follow **Next
decision…** to a player, select a hand, choose **Lock hand…** and enter percentages
totaling 100%. Then choose **Solve with locks**.

In a solved street, select a hand, click **Lock hand…** and choose **Lock and re-solve**.
**Solve → Unlock selected hand** removes the lock and solves again. **Node locked** marks
a street with locks.
