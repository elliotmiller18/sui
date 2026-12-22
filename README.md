# Sui

A native macOS poker range viewer and postflop solver. Built with Swift/AppKit
and a bundled [TexasSolver fork](vendor/TexasSolver-console/SUI-FORK.md), with
no web server.

> **100% vibe coded — use at your own risk.** I can’t write Swift, and this is
> not the level of code quality I typically aim for. This is an experimental
> personal project; don’t assume the poker strategies or the code are correct.

## Build and run

Requires macOS, Xcode Command Line Tools, Python 3, CMake, and LLVM/OpenMP.
Using Homebrew:

```sh
xcode-select --install       # If the developer tools are not installed
brew install cmake llvm python
./scripts/build.sh
open Sui.app
```

The build finds LLVM through `brew --prefix llvm`. For another installation,
set `SUI_LLVM_ROOT=/path/to/llvm`. Double-click `Sui.app` in Finder to launch it.
The app appears at the repo root and intermediate build files go in `build/`.
Lookup tables are bundled as compressed data and unpacked during the build;
no poker data is downloaded by the build.

The app bundles OpenMP, charts, lookup tables, engine source and license notices.
Recipients do not need Homebrew to run an app built for their machine. Builds
are for the host architecture, unsigned for distribution and not notarized.
The minimum macOS version also depends on the bundled OpenMP runtime and is
recorded in the app's `Info.plist`; building on a newer Mac does not guarantee
compatibility with older macOS versions.

## Use

Start with **Preflop**, choose a table and rake preset, then select actions in the
inspector. **Load range** is available beside **Edit range**. **Save range**
appears beside rake after strategy edits.
Use **Save solve** / **Load solve** at the upper right for a full hand, including
its preflop context and linked flop-through-river strategies. Click an action in
history to return to its decision.

Unraked currently uses manual ranges; no unraked GTO pack is bundled. NL50 and
NL500 retain their imported chart assumptions. Postflop is heads-up and no-rake.

- [Usage guide](docs/usage.md): create/load ranges, solve, rewind and save hands.
- [Menus and input reference](docs/interactions.md): commands, states, shortcuts and open decisions.
- [Product behavior](docs/product.md): feature contracts and terminology for development.
- [Documentation map](docs/README.md): architecture, CLI, storage and source references.

## Regression checks

```sh
./scripts/test.sh             # Full suite, including real solver runs
./scripts/test.sh --preflop   # Preflop navigation, range editing, and CLI smoke
./scripts/test.sh --sizes     # All size choices, custom subsets and stack caps
./scripts/test.sh --flop      # Flop-to-river solve and navigation
./scripts/test.sh --handoff   # Preflop-to-flop solve handoff
```

Tests copy the source into a temporary workspace, build there, and remove it
on success, failure or interruption. Binaries, compiler caches and solver outputs stay out of the working tree.
The test workspace excludes the local benchmark archive. Existing `build/` and
user solve directories are not touched. The full suite checks parsing, error
handling, 2–9 player preflop navigation, selected sizes, carried ranges/stacks,
preflop handoff, and flop → turn → river → showdown. Small fixtures do not
establish broad-range convergence or performance.

## Repository layout

| Path | Contents |
| --- | --- |
| `Sources/` | Native app, poker flow, CLI and solver runner |
| `assets/solver/` | Chart data, compressed runtime tables and provenance |
| `vendor/TexasSolver-console/` | Engine source, minimal fmt dependency and licenses |
| `scripts/` | Build, isolated test runner and chart import tools |
| `tests/` | CLI and real-solver regression suites |
| `docs/` | Usage, architecture and sharing notes |

## Sharing

See [sharing checklist](docs/sharing.md) and
[third-party notices](THIRD_PARTY_NOTICES.md) before making the repository public
or distributing app bundles. Downloaded chart redistribution permissions have
not been established. The project's own license also needs an explicit choice;
third-party licenses remain in their respective directories.

Generated apps, solve outputs and local IDE files are ignored. The largest
source asset is a ~6.4 MiB compressed lookup table. The initial Git commit
contains old uncompressed tables and a sample strategy output; deleting them
from the current tree does not remove them from existing Git history.

The bundled engine defaults to `flat`, which solves a street at a time over
contiguous arrays and shares work between equivalent suits. See the
[flat engine](docs/solver-flat.md). `safe` selects the full-precision recursive
engine. Use `./build/sui view --solver-optimizations baseline`
for the legacy layout or `memory` to round stored average strategies to bfloat16.
See [solver optimization options](docs/solver-optimization-experiments.md)
for individual switches, accuracy tradeoffs, checkpoint/resume and the profiling
harness. For large flops and turns, [compact river averages](docs/solver-river-storage.md)
reduce RAM usage while keeping learning regrets at full precision.
