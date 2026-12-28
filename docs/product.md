# Product behavior

What Sui does. [Interactions](interactions.md) owns commands, input and drafts.
Behavior marked **Proposed** is not implemented.

## Vocabulary

| Term | Meaning |
| --- | --- |
| Hand | One sequence from preflop through its board cards and actions |
| Decision | A player's opportunity to act, before the action is taken |
| Range | One player's hand or combo weights at a point in the hand |
| Range preset | A named, reusable set of action mixes, stored by preflop decision |
| Solve | A saved full hand: player ranges, actions and linked postflop strategies. `HandStudy` in code |
| Street strategy | One immutable solver export, which several saves can share |
| Rake preset | Imported preflop assumptions (NL50, NL500), or Unraked manual mode. It never affects postflop |
| Reach | The weight a hand keeps after its player's earlier actions and board removal |

## Rules

- Editing a preflop range does not solve preflop. Bundled charts are never changed.
- Players' ranges are independent. A range copied from another table size or seat is
  not presented as solved for its new place.
- Postflop is heads-up and no-rake. There is no bundled unraked GTO pack.
- Keep on-screen text functional and unused space empty. Explanations go in tooltips.

## Features

### F01 — Configure a hand

- Preflop uses 100 BB stacks, 0.5/1 blinds, no ante and 2–9 players. NL50 covers
  every table size and NL500 six players. Unraked starts every decision at fold, or
  check when free.
- Changing the table, mode or rake starts a new hand. The last solve stays available
  through history.
- Re-raise limit, RAM budget and threads are remembered. The launch rake is not.

### F02 — Edit and reuse ranges

- Raise, fold and the applicable limp, call or check total 100%. A group edit applies
  one mix to every selected hand, starting from their combination-weighted average.
- Raises use the chart's size. Otherwise opens are 2.5 BB (3 BB from the small blind)
  and reraises are 3×, capped at 100 BB.
- A preset can hold many decisions. A decision without a custom mix uses the bundled
  chart, or fold/check. Unraked never falls back to a raked chart.
- Position organizes the library and does not limit use. Loading applies a preset to
  any seat, adapts its passive action and returns to play without saving a copy.
- Presets with the same decisions and mixes are rejected as duplicates; the message
  names the existing one.
- The browser's tree runs rake → table size → position and opens at the current seat.
  Selecting a parent includes everything below it. Filters and sortable columns cover
  the same fields and creation date. Show default ranges, off at first, adds bundled
  charts and the blank manual range. Unknown creation dates stay unknown.
- Each saved decision is tagged internally with the last action of an opponent still
  in the hand. The browser does not show the tags.

### F03 — Edit starting ranges

- After preflop, or in postflop, Edit range changes each remaining player's weights.
  Load range fills them from a source's Raise, Call/Limp or Continue part.
- Applying returns to setup. The previous strategy stays until another solve succeeds.
- Exact-combo ranges cannot be edited by hand class. Sui says so and keeps them.

### F04 — Solve postflop

- A solve needs a valid board, two compatible ranges, a pot, a stack and at least one
  bet size. The sizes apply to both players' bets, raises and donks on every street,
  and cap at the remaining stack.
- Each new street is solved again from the exact combos, pot and stacks that the
  actions left. Changed settings affect only the next solve.
- Solves target 2% exploitability and stop at 200 iterations. There is no time limit.
- A setup that was already solved with the same engine opens from the library.
- Stop now finishes the iteration and keeps the result. Cancel offers to save once a
  preview is visible; otherwise it returns to the previous street or setup.
- Failed and cancelled solves keep the previous one. A solve over the RAM budget
  offers to retry with a larger budget. Previews are never saved.
- Low memory compresses future river averages, which can slightly change EVs and
  convergence. It is saved with the solve and carries to the next street.
- Threads (default 8, or every core on a smaller Mac) never change a result.
- The dice deal a flop that leaves both ranges a possible hand, or one legal card.

### F05 — Navigate a hand

- History returns to any decision with its reach, pot and stacks, including reraises
  within a street. Automatic folds have no decision.
- Later streets survive a rewind. Playing differently adds a branch to the same hand.
- Exploring preflop, changing the game or applying ranges keeps the last solve.
  Returning to a solved street restores its game and ranges.
- Preflop is always available. Navigation is blocked during a solve.

### F06 — Save and load hands

- The first solved street creates a hand record, and later streets and actions update
  it. Save solve names or renames that record. There is no Save As.
- Automatic names include both seats, the preflop pot type when known, and every
  dealt card on the saved line. Cards use plain-text ranks and suits. Automatic
  names follow the saved line as it grows, and custom names can contain Unicode.
- A postflop rewind is saved by Save solve, by Save on exit or by the next action.
  Exploring preflop does not move the saved position.
- Load solve filters by table size, then Preflop or Postflop. Range presets are only
  in Load range.
- Import copies a finished run folder. Missing preflop details are not guessed.
- An unsolved standalone setup is not fully saved yet (D03).

### F07 — Inspect frequencies

- Preflop uses hand-class frequencies. Postflop uses exact combos, with class averages
  weighted by reach.
- A postflop grid cell colors the share of its board-legal combos that reach the
  decision. Its gray portion shows the remaining share. Action frequencies describe
  the strategy within the colored portion. The original reach scale carries forward
  when a new street normalizes its solver ranges.
- Blocked, unreachable and missing combos look different from Fold.

### F08 — Lock decisions

- A lock fixes one hand class's mix at one decision of the current street, for either
  player, and totals 100%. Several can apply together.
- Set node locks picks decisions before the first solve, which then opens at the start
  of the street. Locking or unlocking a solved decision solves the street again and
  returns to it.
- Exploitability is measured against responses that respect the locks.
- Locks belong to their street. The next street starts from the ranges they produce.
