#pragma once
#include "Card.h"
#include "GameTree.h"
#include <functional>
#include <iosfwd>

namespace sui {
using Ranges = std::vector<std::vector<PrivateCards>>; // by player

// Discounted CFR state for one tree, board and pair of ranges. Per-hand arrays
// are in range order; strategies are indexed by action * hands + hand.
class Engine {
public:
  enum Mode { Train, BestResponse, Policy };
  // Receives hero values and opponent reach for each decision of the hero on
  // the first street.
  using Visit =
      std::function<void(const GameTreeNode &, const std::vector<float> &value, const std::vector<float> &reach)>;

  virtual ~Engine() = default;
  virtual size_t stateBytes() const = 0;
  virtual void allocate() = 0;
  // Counterfactual values at the root. Iterations count from one.
  virtual std::vector<float> run(Mode mode, int hero, int iteration, const Visit *visit = nullptr) = 0;
  // Average strategy after dealing the given cards, before node locks. Empty
  // when a card is already on the board.
  virtual std::vector<float> average(const GameTreeNode &node, const std::vector<int> &dealt) const = 0;
  virtual void checkpoint(std::ostream &out) const = 0;
  virtual void restore(std::istream &in, int completed) = 0;
};
} // namespace sui
