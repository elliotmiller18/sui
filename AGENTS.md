# UI preferences

- Keep UI copy minimal and functional. Do not add decorative taglines, obvious explanations, instructional filler, or labels that merely describe the visualization.
- Avoid text such as “169 hand classes”, “suited above”, “pairs on the diagonal”, “Poker study”, or “Your strategy appears here”. Leave unused space empty instead of filling it with prose.
- Keep necessary control labels, actual hand/solver data, meaningful status, errors, and concise section labels. Put optional explanations in tooltips rather than persistent UI text.
- Apply these preferences to future UI changes without reintroducing removed filler.

- Load range stays beside Edit range / Use range and is available without entering edit mode. Show Save range beside rake only after actual strategy edits. Keep Save solve then Load solve on the upper right.
- Loading a saved range must not ask whether to edit it or create a copy. Ask that choice only when saving a loaded or saved preset; never overwrite a source preset silently.
- A saved solve represents one full hand, including each player's preflop ranges and the linked flop-through-river strategies. History navigation must support individual decision nodes.

# Product documentation

- Before changing UI behavior, read docs/product.md and docs/interactions.md. Product owns vocabulary, workflows and feature contracts; Interactions owns command IDs, menus, shortcuts, availability and decisions. Keep docs/usage.md task-based and limited to implemented behavior.
- Define app-owned commands in Sources/Commands.swift and route matching menus/buttons/shortcuts through shared availability and dispatch. Preserve AppKit text editing and modal focus ownership.
- For feature changes, update the relevant Fxx contract, command/state table and task instructions together. Mark unimplemented behavior Proposed and record unresolved choices in the Decisions table.
- Run python3 scripts/check-docs.py for documentation changes and the behavioral tests affected by implementation changes.

- ⌘S / ⌘O follow the active editor: range save/load while editing a preflop range, solve save/load otherwise. Modal editors own local save/load operations; never dispatch through them to the background workspace.
- Leaving changed range drafts offers Save / Discard / Cancel, including configuration, navigation, reset, close and quit. Continue only after successful save or explicit discard; cancelled naming and failed writes must retain the draft and abort the pending exit.

- Range editing supports replacement rectangle selection and additive Shift-click/Shift-drag. Clicking a selected cell edits the entire group; the clicked hand determines the next pure action. Selection alone must not modify weights.
- Group edit dialogs show exact compact hand runs in a fixed heading viewport; shrink/wrap/scroll within it rather than changing window size or surrounding spacing.
- ⌘Z / ⇧⌘Z undo/redo one range batch at a time, with native text undo taking priority in text fields. Range undo is separate from hand-history rewind and must not delete saved data.

- Escape clears a focused range grid selection. A plain left/right/Control-click outside a multi-hand group clears it without editing the clicked hand; dragging still selects a replacement rectangle.

- Saved-range positions are library categories, not usage restrictions. Loading applies an unchanged preset in any seat and returns to play without a duplicate preset write; only actual mix edits require save/discard resolution.
- Range browser: left disclosure tree is rake → table size → position. Right scrollable list supports sorting by name, rake, table size, position and creation date. Missing legacy creation dates stay unknown.
