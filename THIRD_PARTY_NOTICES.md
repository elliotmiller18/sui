# Third-party components and data

| Component | Origin | Recorded license / status |
| --- | --- | --- |
| TexasSolver console engine | [bupticybee/TexasSolver](https://github.com/bupticybee/TexasSolver), revision `6dfb65b4d7ed081da509e8d8c3d82138c4708267` | [GNU AGPL v3](vendor/TexasSolver-console/LICENSE); changes recorded in [SUI-FORK.md](vendor/TexasSolver-console/SUI-FORK.md) |
| JSON for Modern C++ 3.7.3 | [nlohmann/json](https://github.com/nlohmann/json), vendored by that engine | MIT, copyright Niels Lohmann; license text in [json.hpp](vendor/TexasSolver-console/include/json.hpp) |
| LLVM OpenMP runtime | Local LLVM installation, copied during build | Apache 2.0 with LLVM exceptions; its `LICENSE.TXT` is included in the app as `OpenMP-LICENSE.txt` |
| Hand-ranking lookup tables | Existing TexasSolver v0.2.0 installation | Origin recorded in [provenance](assets/solver/PROVENANCE.md); checksums in [resources](assets/solver/resources/README.md) |
| Original NL500 preflop pack | Existing TexasSolver installation | No separate redistribution license recorded |
| NL50-style preflop charts | Poker Trainer `Cash_100_GTO` | No redistribution permission recorded; [source details](assets/solver/preflop/README.md) |
| Heads-up preflop charts | SolvePoker | No redistribution permission recorded; [source details](assets/solver/preflop/README.md) |

## Before distributing

- Resolve redistribution permission for the chart packs and confirm the status
  of the lookup tables. Recording a source does not establish permission.
- Choose a license for Sui's own code. There is none yet, and nothing here
  relicenses third-party material.
- Publish the source of the same revision with any app build. The app bundles the
  engine source and the licenses it needs.
- Build for the recipient's architecture, then sign and notarize the app.
- Git history still contains a 26 MiB sample strategy and uncompressed lookup
  tables. Rewrite it, or start a new repository, before a first public push.
