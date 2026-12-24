# Command line

```sh
./build/sui view                      # Open the app at the first preflop decision
./build/sui view --position UTG       # Open one imported chart
./build/sui list --position UTG       # JSON catalog with exact spot IDs
./build/sui export --position UTG --spot ID

# Solve a street, then open it:
./build/sui postflop --board Qs,8d,7h,2c --pot 4 --stack 10 \
  --ip-range T9s --oop-range JTs,43s --out /tmp/my-new-postflop

# Run a TexasSolver command file:
./build/sui solve --input /path/to/commands.txt --out /tmp/my-new-solve --timeout 120
```

`./build/sui --help` lists every option.

- `list` and `export` read the six-player NL500 files unless `--ranges` names
  another folder. `export` needs `--spot` when several spots match. Frequencies
  follow the order of the returned actions.
- Invalid ranges, repeated hands and existing output directories are rejected.
  Chart rounding of up to 0.2 percentage points above 100% is normalized.
- `--solver-optimizations` accepts the [engine options](solver.md) `flat`,
  `flat,compact-river` and `recursive`. `SUI_SOLVER_OPTIMIZATIONS` does the same
  when launching the app.

The engine runs on its own too:

```sh
engine=Sui.app/Contents/Resources/solver
"$engine/console_solver" --help
"$engine/console_solver" -i /path/to/input.txt -r "$engine/resources" --plan-storage 1
```

Its commands are TexasSolver's, plus [Sui's additions](../vendor/TexasSolver-console/SUI-FORK.md#added-console-commands).
