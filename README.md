# Sui

A native macOS poker range viewer and postflop solver, built with Swift/AppKit
and a bundled [TexasSolver fork](vendor/TexasSolver-console/SUI-FORK.md).

> **100% vibe coded — use at your own risk.** I can’t write Swift, and this is
> not the level of code quality I typically aim for. This is an experimental
> personal project; don’t assume the poker strategies or the code are correct.

## Build and run

Requires macOS, Xcode Command Line Tools, Python 3, CMake and LLVM/OpenMP:

```sh
xcode-select --install       # If the developer tools are not installed
brew install cmake llvm python
./scripts/build.sh
open Sui.app
```

Set `SUI_LLVM_ROOT=/path/to/llvm` to use an LLVM that Homebrew did not install.
Nothing is downloaded during the build.

The app is self-contained but built for this Mac's architecture, and is neither
signed for distribution nor notarized. Its minimum macOS version follows the
bundled OpenMP library.

## Documentation

- [Usage](docs/usage.md) and the [command line](docs/cli.md)
- [Product behavior](docs/product.md) and [commands, input and drafts](docs/interactions.md)
- [Architecture](docs/architecture.md), [solver engine](docs/solver.md) and [saved data](docs/solve-cache.md)
- [Preflop chart sources](assets/solver/preflop/README.md)
- [Roadmap](docs/roadmap.md)
- [Third-party components and distribution](THIRD_PARTY_NOTICES.md)

## Tests

```sh
./scripts/test.sh                          # Everything, including real solves
./scripts/test.sh preflop-ranges smoke     # Only these tests
```

Tests build in a temporary copy that is removed afterwards. The working tree,
`Sui.app` and saved solves are not touched.
