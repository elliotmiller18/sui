#pragma once
#include "RiverCombs.h"
#include <array>
#include <atomic>
#include <compairer/Compairer.h>
#include <mutex>
#include <unordered_map>
#include "tools/SuiOptions.h"
struct CompactRiverComb {
  // The deck has at most 1326 private combos. Keep both blocker IDs in
  // the sorted stream so both showdown sweeps can skip the range indirection.
  uint16_t rank, reach_prob_index;
  uint8_t card1, card2;
};
struct RiverCacheEntry {
  vector<RiverCombs> original;
  vector<CompactRiverComb> compact;
  const vector<PrivateCards> *range = nullptr;
};
struct RiverCombView {
  const RiverCacheEntry *entry;
  shared_ptr<RiverCacheEntry> pin;
  struct Hand {
    int rank;
    const PrivateCards &private_cards;
    int reach_prob_index;
  };
  size_t size() const {
    return entry->range ? entry->compact.size() : entry->original.size();
  }
  Hand operator[](size_t i) const {
    if (entry->range) {
      const auto &c = entry->compact[i];
      return {c.rank, entry->range->at(c.reach_prob_index), c.reach_prob_index};
    }
    const auto &c = entry->original[i];
    return {c.rank, c.private_cards, c.reach_prob_index};
  }
};
// Written for Sui. Reach is never negative, so a zero-reach opponent hand only
// ever adds +0 to a leaf sum. Dropping it leaves every rounded sum unchanged.
struct LiveHand {
  uint16_t rank;
  uint8_t card1, card2;
  float weight;
};
constexpr size_t maxPrivateHands = 52 * 51 / 2;
// Keeps rank order. Always write, then advance only past a live hand: zeros are
// common and irregular, so a branch per hand would mispredict.
inline size_t gatherLive(const vector<float> &reach,
                         const vector<CompactRiverComb> &hands,
                         LiveHand *live) {
  size_t n = 0;
  for (const auto &h : hands) {
    const float weight = reach[h.reach_prob_index];
    live[n] = {h.rank, h.card1, h.card2, weight};
    n += weight != 0.f;
  }
  return n;
}
// Counted once per leaf. A dead leaf has no opponent hand left, so every
// counterfactual value is zero. Integer sum, so the compiler can vectorize it.
inline size_t countLive(const vector<float> &reach) {
  if (!sui::options.deadLeaf && !sui::options.liveHands)
    return reach.size();
  uint32_t live = 0;
  for (const float weight : reach)
    live += weight != 0.f;
  return live;
}
inline bool deadLeaf(size_t live) { return sui::options.deadLeaf && !live; }
// Measured break-even points. Gathering costs about as much as a few additions.
// Rank comparisons dominate showdowns, so they need far fewer live hands.
inline bool sparseFold(size_t live, size_t hands) {
  return sui::options.liveHands && live * 2 <= hands;
}
inline bool sparseShowdown(size_t live, size_t hands) {
  return sui::options.liveHands && live * 8 <= hands;
}
// Both training and best response use the same ordered win/loss sweeps.
void compactShowdown(vector<float> &payoffs, const vector<float> &reach,
                     const vector<CompactRiverComb> &hero,
                     const vector<CompactRiverComb> &villain, float win,
                     float lose, size_t live);

class RiverRangeManager {
public:
  RiverRangeManager();
  explicit RiverRangeManager(shared_ptr<Compairer> evaluator);
  void initialize(uint64_t board);
  RiverCombView getRiverCombos(int player, const vector<PrivateCards> &range,
                               const vector<int> &board);
  RiverCombView getRiverCombos(int player, const vector<PrivateCards> &range,
                               uint64_t board);

private:
  struct Slot {
    std::atomic<RiverCacheEntry *> published{nullptr};
    std::mutex lock;
    std::unique_ptr<RiverCacheEntry> owner;
  };
  struct Indexed {
    std::array<Slot, 2758> slots;
  };
  unordered_map<uint64_t, RiverCacheEntry> maps[2];
  shared_ptr<Compairer> handEvaluator;
  shared_ptr<mutex> maplock;
  shared_ptr<Indexed> indexed;
  uint64_t initialBoard = 0;
  RiverCacheEntry build(const vector<PrivateCards> &range, uint64_t board);
};
