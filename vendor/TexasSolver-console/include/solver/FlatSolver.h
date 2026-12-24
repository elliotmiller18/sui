#pragma once
// The whole game as flat arrays, one street at a time.
//
// A Forest holds every betting node of one street that shares a set of boards.
// For one board, opponent reach flows down the street once, all of its leaves
// are scored together eight at a time, each next card is solved the same way,
// then values flow back up. River hands are stored weakest first, so regrets,
// averages, reach and values share one contiguous index. Suit-equivalent cards
// are solved once. See docs/solver.md.
#include "ranges/RiverRangeManager.h"
#include "solver/Engine.h"
#include <array>
#include <cstdlib>
#include <memory>
#include <unordered_map>
#include <vector>
namespace sui {
// Positions in the opponent's prefix sums that bound one hand's showdown.
struct HeroRef {
  uint16_t lo, hi, a0, a1, b0, b1, ta, tb;
};
// One player's legal hands on one board.
struct Side {
  std::vector<uint16_t> index; // range index; weakest first on the river
  std::vector<uint8_t> c1, c2;
  std::vector<int16_t> same; // opponent position of the same two cards, or -1
  std::vector<HeroRef> ref;  // river only
  std::vector<uint16_t> q1, q2; // river: my slots in the per-card prefix lists
  uint16_t start[53];
  size_t hands() const { return index.size(); }
  size_t padded() const { return (index.size() + 3) & ~size_t(3); }
};
struct Board {
  Side side[2];
};
using Suits = std::array<int, 4>;
// One next card, with every suit-equivalent copy of it.
struct Deal {
  int row, card;
  const Board *board;
  std::vector<std::pair<int, Suits>> images;    // copied card, relabeling
  std::vector<uint16_t> from[2];                // parent position of each hand
  std::vector<std::vector<uint16_t>> copies[2]; // the same for each image
};

class FlatSolver : public Engine {
public:
  static constexpr int maxActions = 12;
  static bool supports(const GameTreeNode &root);
  // Prepares boards and the storage plan. Locks must already be installed on
  // the first street's nodes.
  FlatSolver(const GameTreeNode &root, const Ranges &ranges, uint64_t board, const std::vector<int> &deck,
             RiverRangeManager &ranks, bool symmetry, bool compactRiver);
  ~FlatSolver() override;
  FlatSolver(const FlatSolver &) = delete;
  FlatSolver &operator=(const FlatSolver &) = delete;

  void allocate() override;
  std::vector<float> run(Mode mode, int hero, int iteration, const Visit *visit = nullptr) override;
  std::vector<float> average(const GameTreeNode &node, const std::vector<int> &dealt) const override;
  size_t stateBytes() const override { return bytes; }
  int symmetries() const { return group; }
  void checkpoint(std::ostream &out) const override;
  void restore(std::istream &in, int completed) override;

private:
  enum Kind : uint8_t { NodeValue, Showdown, Mass, Chance };
  struct Ref {
    Kind kind;
    int id;
    float scale;
  };
  struct Lock {
    int position;
    const std::vector<float> *mix;
  };
  struct Node {
    const GameTreeNode *src;
    int player, actions;
    int before, order;   // this player's earlier actions and nodes
    int slot[2], out[2]; // reach read and written, per traversing player
    Ref child[2][maxActions];
    std::vector<Lock> locks;
  };
  struct Plan {
    std::vector<int> showdown, mass;
    int slots = 0;
  };
  struct Forest {
    std::vector<Node> nodes;
    Plan plan[2];
    std::vector<std::array<Ref, 2>> roots;
    std::vector<const GameTreeNode *> chance;
    std::vector<std::array<int, 2>> chanceSlot;
    struct Next {
      std::unique_ptr<Forest> forest;
      std::vector<int> leaves;
    };
    std::vector<Next> next;
    int depth = 0, actions[2] = {0, 0}, count[2] = {0, 0};
    bool thresholds = false; // river averages as byte cumulative frequencies
    std::vector<size_t> base; // byte offset of each board's block
    size_t bytes = 0;
    unsigned char *state = nullptr;
    ~Forest() { free(state); }
  };
  struct Frame {
    std::vector<float> store;
    std::vector<uint8_t> alive;
    float *reach, *S, *M, *value, *chance, *zero, *sink;
    size_t sh, sk;
  };
  struct Rates {
    Mode mode;
    int hero, iteration;
    float alpha, weight, step;
    float unit[3];
  };

  const Ranges &ranges;
  int deckSize, boardCards, group = 1, trained = 0;
  bool compactRiver;
  float maxPayoff = 0;
  size_t bytes = 0;
  std::vector<std::unique_ptr<Board>> owned;
  std::vector<std::vector<const Board *>> rows;      // [depth][row]
  std::vector<std::vector<std::vector<Deal>>> deals; // [depth][row] -> next cards
  std::vector<int> lookup[2];                        // card pair -> range index
  std::vector<uint16_t> orbit[2]; // first-street position of each symmetric twin
  Forest top;
  std::unordered_map<const GameTreeNode *, std::pair<const Forest *, int>> located;
  Frame root;
  mutable std::vector<float> results;

  Ref add(Forest &f, const GameTreeNode &n, int hero, int slot, int &nodes, int &chances);
  void compile(Forest &f, const std::vector<const GameTreeNode *> &roots, int cards);
  void buildBoards(uint64_t start, const std::vector<int> &deck, RiverRangeManager &ranks,
                   const std::vector<Suits> &symmetries);
  std::vector<Suits> findSymmetries(uint64_t board, bool enabled) const;
  void plan(Forest &f);
  void allocate(Forest &f);
  template <class F> void withState(const Forest &f, const Node &n, int row, const Board &b, F use) const;
  void prepare(const Forest &f, Frame &x, const Board &b, int hero) const;
  void down(const Forest &f, Frame &x, const Board &b, int row, const Rates &r) const;
  void up(const Forest &f, Frame &x, const Board &b, int row, const Rates &r) const;
  void next(const Forest &f, Frame &x, int row, const Rates &r) const;
  void solve(const Forest &parent, const Frame &px, const Forest::Next &n, const Deal &d, const Rates &r, float *out,
             size_t stride) const;
};
} // namespace sui
