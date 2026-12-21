# UI preferences

- Keep UI copy minimal and functional. Do not add decorative taglines, obvious explanations, instructional filler, or labels that merely describe the visualization.
- Avoid text such as “169 hand classes”, “suited above”, “pairs on the diagonal”, “Poker study”, or “Your strategy appears here”. Leave unused space empty instead of filling it with prose.
- Keep necessary control labels, actual hand/solver data, meaningful status, errors, and concise section labels. Put optional explanations in tooltips rather than persistent UI text.
- Apply these preferences to future UI changes without reintroducing removed filler.

- Keep Game, Range and Load solve in one header row. Game opens the rake, table size and mode controls. Range offers Load range and Edit range in play. Show Save range in the editor after edits and in Range when an applied range still needs saving. Show Save solve before Load solve in postflop.
- Loading a saved range must not ask whether to edit it or create a copy. Ask that choice only when saving a loaded or saved preset; never overwrite a source preset silently.
- A saved solve represents one full hand, including each player's preflop ranges and the linked flop-through-river strategies. History navigation must support individual decision nodes.

# Product documentation

- Before changing UI behavior, read docs/product.md and docs/interactions.md. Product owns vocabulary, workflows and feature contracts; Interactions owns command IDs, menus, shortcuts, availability and decisions. Keep docs/usage.md task-based and limited to implemented behavior.
- Define app-owned commands in Sources/Commands.swift and route matching menus/buttons/shortcuts through shared availability and dispatch. Preserve AppKit text editing and modal focus ownership.
- For feature changes, update the relevant Fxx contract, command/state table and task instructions together. Mark unimplemented behavior Proposed and record unresolved choices in the Decisions table.
- Run python3 scripts/check-docs.py for documentation changes and the behavioral tests affected by implementation changes.

- ⌘S / ⌘O follow the active editor: range save/load while editing a preflop range, solve load in play, and solve save in postflop. Modal editors own local save/load operations; never dispatch through them to the background workspace.
- Use range applies a draft and keeps it available to save later. Other exits from changed range drafts offer Save / Discard / Cancel, including configuration, navigation, reset, close and quit. Continue only after successful save or explicit discard; cancelled naming and failed writes must retain the draft and abort the pending exit.

- Range editing supports replacement rectangle selection and additive Shift-click/Shift-drag. Clicking a selected cell edits the entire group; the clicked hand determines the next pure action. Selection alone must not modify weights.
- Group edit dialogs show exact compact hand runs in a fixed heading viewport; shrink/wrap/scroll within it rather than changing window size or surrounding spacing.
- ⌘Z / ⇧⌘Z undo/redo one range batch at a time, with native text undo taking priority in text fields. Range undo is separate from hand-history rewind and must not delete saved data.

- Escape clears a focused range grid selection. A plain left/right/Control-click outside a multi-hand group clears it without editing the clicked hand; dragging still selects a replacement rectangle.

- Saved-range positions are library categories, not usage restrictions. Loading applies an unchanged preset in any seat and returns to play without a duplicate preset write; only actual mix edits require save/discard resolution.
- Range browser: left disclosure tree is rake → table size → position and opens at the current seat. The right pane has the same filters, shows the full selected preset name, and sorts by name, position, rake, table size and creation date. Opponent action tags are internal to each saved decision. Missing legacy creation dates stay unknown.
