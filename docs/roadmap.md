# Roadmap

- **EV of each action, in BB.** Show expected values per combo and action in the
  inspector, taken from solver payoffs rather than inferred from equity or
  frequencies. Choose and label the reference first: final stack or net change,
  and which earlier investments count. Average hand classes by compatible reach
  and keep suit-specific values. The engine already exports each hand's value at
  every current-street decision; values per action, the display and validation
  remain.
- **Preflop solving.** Solve responses to supplied ranges, such as an opponent who
  opens too loose. Start with a tractable scope, such as a heads-up continuation
  after a fixed open, and settle the betting, rake and stack assumptions. A full
  nine-player equilibrium is a much larger problem.
- **Multiway postflop solving.** The engine solves two players.

Open interaction questions are in [Interactions](interactions.md#open-decisions).
