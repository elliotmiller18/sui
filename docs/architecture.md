# Architecture

How the app implements [Product](product.md) and [Interactions](interactions.md).

| File | Responsibility |
| --- | --- |
| `main.swift` | CLI commands and app launch |
| `Desktop.swift` | Window, workspace state, grid, history strip, inspector, solve lifecycle |
| `Commands.swift` | Command catalog, menus, shortcuts and dispatch |
| `Core.swift` | Range parsing, hand classes and combos, charts, selection outlines |
| `Preflop.swift` | Charts, betting order, range profiles and the preset store |
| `Postflop.swift` | Solve inputs, solver scripts, strategy tree navigation |
| `Solver.swift` | Engine process, progress, cancellation, memory budget |
| `SolveCache.swift` | Strategy packages and saved hands |
| `RangeEditor.swift` | In-window editors and the percentage dialog |
| `SolveLibraryView.swift` | Solve browser, range browser, starting-range editor |
| `CardPicker.swift`, `SuitBreakdown.swift` | Card picker, suit combinations |

## Preflop to postflop

`Preflop` follows a chart library through position order and carries each player's
cumulative hand weights, pot and stacks. Custom mixes are stored per betting line
as `[fold, call or check, limp, raise]` and applied to that reach. The library's
own reach is tracked separately, so an edited decision does not distort the source
chart of a later one. `handoff()` turns two remaining players into a
`PostflopHandoff`, which becomes a `PostflopInput`.

`PostflopInput.script()` writes the engine's command file. Its text is also the
identity of a saved solve, so any change to it stops older solves from matching.
That is why it keeps a fixed thread line: the user's thread choice only enters the
script that is run. The engine counts the opening bet as a raise, so the script
adds one to the re-raise limit.

`Postflop` walks the exported tree. It records each action, checks the exported
frequencies while both charting and replaying, and builds the next street's input
from exact combos conditioned on the actions taken. The engine models future
streets but exports only the current one.

## Running the engine

`runSolver` gives every run its own new directory, writes `setup.json` before
launch and has no default timeout. A run targets 2% exploitability within 200
iterations. Cancel terminates the process, and kills it if needed after two
seconds. Every run gets a new controller, so a cancellation cannot leak into the
next one.

- Live root strategies arrive as lines on stdout. The reader keeps the newest
  complete frame and passes other lines to the log. The UI polls every 100 ms.
- The app holds the write end of the engine's stdin. The engine exits when it
  closes, however the app dies.
- The engine reports the storage it needs when it rejects a solve. The retry sheet
  offers that amount rounded up to a whole GiB.

[Solver engine](solver.md) covers the engine; [Saved data](solve-cache.md) covers
what happens to a finished run.

## Commands and drafts

Buttons, menus and shortcuts go through `SuiCommands.execute`, which checks
`Desktop.commandEnabled` again before `performCommand`. ⌘S and ⌘O move between the
File and Range menus with the active editor. A `RangeOverlay` or sheet blocks
workspace commands and handles its own ⌘S and ⌘O, including from a text field.

A preflop edit keeps two baselines. Discard restores the snapshot taken on entry.
Dirty checks compare mixes with the prepared or loaded profile, so opening an
editor, copying a preset or rounding a percentage does not count as a change.
`Desktop.resolveRangeEdits` runs the single Save / Discard / Cancel choice for
nested drafts, and window close and quit wait for it. Its continuation runs only
after a successful write or an explicit discard.

`RangeEditHistory` holds up to 200 undo steps. Edits create steps; selections do not.

## Build

`scripts/build.sh` builds the engine with CMake, bundles OpenMP through a relative
path, unpacks the lookup tables and compiles the app. `scripts/swiftc.sh` works
around Swift 5.10 toolchains that cannot read newer SDKs. `scripts/test.sh` does
the same in a temporary copy, then runs the tests four at a time.
