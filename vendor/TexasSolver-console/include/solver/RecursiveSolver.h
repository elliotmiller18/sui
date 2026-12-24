#pragma once
#include "ranges/RiverRangeManager.h"
#include "solver/Engine.h"
#include <unordered_map>

namespace sui {
// Plain recursive CFR, independent of FlatSolver's layout, vector code and suit
// symmetry. Tests compare the two, and menus too wide for FlatSolver use it.
class RecursiveSolver : public Engine {
public:
  RecursiveSolver(const GameTreeNode &root, const Ranges &ranges, uint64_t board, const std::vector<int> &deck,
                  RiverRangeManager &ranks);
  size_t stateBytes() const override { return bytes; }
  void allocate() override;
  std::vector<float> run(Mode mode, int hero, int iteration, const Visit *visit = nullptr) override;
  std::vector<float> average(const GameTreeNode &node, const std::vector<int> &dealt) const override;
  void checkpoint(std::ostream &out) const override;
  void restore(std::istream &in, int completed) override;

private:
  using Values = std::vector<float>;
  struct Pass {
    Mode mode;
    int hero, iteration;
    const Visit *visit;
  };
  // Regrets then averages for each runout. A runout's row is its cards'
  // positions among the undealt cards.
  struct State {
    const GameTreeNode *node;
    size_t rows;
    Values values;
  };
  const GameTreeNode &root;
  const Ranges &ranges;
  const uint64_t initialBoard;
  std::vector<int> undealt;
  RiverRangeManager &ranks;
  std::vector<int> same[2]; // the opponent's index of the same two cards, or -1
  std::vector<State> states;
  std::unordered_map<const GameTreeNode *, size_t> located;
  size_t bytes = 0;

  void plan(const GameTreeNode &node, size_t rows);
  Values play(const GameTreeNode &node, const Values &reach, uint64_t board, size_t row, const Pass &pass);
  Values deal(const GameTreeNode &node, const Values &reach, uint64_t board, size_t row, const Pass &pass);
  Values fold(const GameTreeNode &node, const Values &reach, uint64_t board, int hero) const;
  Values showdown(const GameTreeNode &node, const Values &reach, uint64_t board, int hero) const;
};
} // namespace sui
