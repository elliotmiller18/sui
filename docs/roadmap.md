# Roadmap

Shared product TODOs. Keep this file in tracked `docs/`; `docs/local/` is
gitignored and holds local profiling reports and experiment data.

- [x] **Editable preflop ranges.** Edit either player's ranges and frequencies
  before the postflop handoff, including opponents who open or call too loose.
  Preserve the original chart and allow restoring it. Editing an imported range
  changes the postflop inputs; it does not solve the preceding preflop decisions.
- [x] **Cached solves for repeated studying.** Save completed solves durably,
  browse and reopen them across app launches, and reuse matching requests.
  Implemented as an automatic durable library, with Load solve browsing,
  import and matching-request reuse. Identity includes effective exact ranges,
  board, pot, stacks, tree settings, solver/data fingerprints and implementation
  options. Saved packages survive resets and new flops. See [solve cache](solve-cache.md).
- [x] **Node locking.** Fix an opponent's action frequencies for selected hands
  at a decision, then re-solve the remaining unlocked strategy. Support partial
  locks, validate frequencies, and clearly distinguish locked solutions from
  ordinary equilibrium solves. Include locks in saved setups and cache identity.
- [ ] **Visible BB EV of each action, to stack.** Export per-combo, per-action
  expected values from the solved strategy and display them in the side panel,
  with a small selected-hand value in the bottom corner. Use solver payoffs,
  not estimates inferred from equity or action frequencies. Define the displayed
  reference explicitly: expected final stack versus net change in stack, and
  which earlier investments are included. Do not silently use a fold-zero
  convention. Aggregate hand classes with compatible-combo reach weights and
  retain suit-specific values. Backend policy-EV export work has started, but
  action values, display, reference convention and validation remain unfinished.
- [ ] **Preflop solving.** Solve optimal responses to supplied ranges, including
  LJ/UTG opponents who open too loose. Start by defining a tractable scope
  (for example, heads-up continuation after a fixed open), betting abstraction,
  rake and stack assumptions. Full nine-player preflop equilibrium solving is a
  separate, much larger problem; the current app navigates imported charts.
- [ ] **Multiway postflop solving.** The current engine solves two players.
  The [solver performance audit](../vendor/TexasSolver-console/multiway/README.md)
  records the work completed so far and the next showdown experiment.

Interaction decisions and current behavior gaps are tracked in [Interactions](interactions.md#decisions).
