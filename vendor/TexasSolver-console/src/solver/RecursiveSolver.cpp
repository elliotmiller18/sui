#include "solver/RecursiveSolver.h"
#include "tools/CheckpointBuffer.h"
#include <algorithm>
#include <cmath>

namespace sui {
namespace {
// Positive parts of one weight per action, normalized for each hand.
std::vector<float> normalize(const float *weights, size_t actions, size_t hands) {
  std::vector<float> mix(actions * hands);
  for (size_t h = 0; h < hands; ++h) {
    float sum = 0;
    for (size_t a = 0; a < actions; ++a)
      sum += std::max(0.f, weights[a * hands + h]);
    for (size_t a = 0; a < actions; ++a)
      mix[a * hands + h] = sum != 0 ? std::max(0.f, weights[a * hands + h]) / sum : 1.f / actions;
  }
  return mix;
}
} // namespace

RecursiveSolver::RecursiveSolver(const GameTreeNode &root, const Ranges &ranges, uint64_t board,
                                 const std::vector<int> &deck, RiverRangeManager &ranks)
    : root(root), ranges(ranges), initialBoard(board), ranks(ranks) {
  for (int card : deck)
    if (!(board >> card & 1))
      undealt.push_back(card);
  for (int p = 0; p < 2; ++p)
    for (const auto &hand : ranges[p]) {
      const auto &other = ranges[1 - p];
      const auto it = std::find_if(other.begin(), other.end(), [&](auto &h) { return h.mask() == hand.mask(); });
      same[p].push_back(it == other.end() ? -1 : it - other.begin());
    }
  plan(root, 1);
}

void RecursiveSolver::plan(const GameTreeNode &node, size_t rows) {
  if (node.type == GameTreeNode::Action) {
    located[&node] = states.size();
    states.push_back({&node, rows, {}});
    bytes += rows * 2 * node.actions.size() * ranges[node.player].size() * sizeof(float);
  }
  for (const auto &child : node.children)
    plan(*child, node.type == GameTreeNode::Chance ? rows * undealt.size() : rows);
}

void RecursiveSolver::allocate() {
  for (auto &s : states)
    s.values.resize(s.rows * 2 * s.node->actions.size() * ranges[s.node->player].size());
}

std::vector<float> RecursiveSolver::run(Mode mode, int hero, int iteration, const Visit *visit) {
  Values reach;
  for (const auto &hand : ranges[1 - hero])
    reach.push_back(hand.weight);
  return play(root, reach, initialBoard, 0, {mode, hero, iteration, visit});
}

std::vector<float> RecursiveSolver::play(const GameTreeNode &node, const Values &reach, uint64_t board, size_t row,
                                         const Pass &pass) {
  const int hero = pass.hero;
  if (node.type == GameTreeNode::Chance)
    return deal(node, reach, board, row, pass);
  if (node.type == GameTreeNode::Fold)
    return fold(node, reach, board, hero);
  if (node.type == GameTreeNode::Showdown)
    return showdown(node, reach, board, hero);

  const size_t actions = node.actions.size(), hands = ranges[node.player].size();
  float *regret = states[located.at(&node)].values.data() + row * 2 * actions * hands;
  float *average = regret + actions * hands;
  auto mix = normalize(pass.mode == Train ? regret : average, actions, hands);
  for (const auto &[hand, fixed] : node.lockedHands)
    for (size_t a = 0; a < actions; ++a)
      mix[a * hands + hand] = fixed[a];

  Values values(ranges[hero].size());
  if (node.player != hero) {
    Values next(hands);
    for (size_t a = 0; a < actions; ++a) {
      for (size_t h = 0; h < hands; ++h)
        next[h] = reach[h] * mix[a * hands + h];
      const auto child = play(*node.children[a], next, board, row, pass);
      for (size_t h = 0; h < values.size(); ++h)
        values[h] += child[h];
    }
    return values;
  }

  std::vector<Values> child;
  for (const auto &next : node.children)
    child.push_back(play(*next, reach, board, row, pass));
  for (size_t a = 0; a < actions; ++a)
    for (size_t h = 0; h < hands; ++h)
      values[h] += mix[a * hands + h] * child[a][h];

  if (pass.mode == BestResponse) {
    for (size_t h = 0; h < hands; ++h)
      if (!node.lockedHands.count(h))
        for (size_t a = 0; a < actions; ++a)
          values[h] = a ? std::max(values[h], child[a][h]) : child[a][h];
  } else if (pass.mode == Policy) {
    if (pass.visit && board == initialBoard)
      (*pass.visit)(node, values, reach);
  } else {
    const double power = std::pow(double(pass.iteration), 1.5), alpha = power / (1 + power);
    const float recent = float(pass.iteration) / (pass.iteration + 1), weight = std::pow(recent, 2.f);
    for (size_t h = 0; h < hands; ++h) {
      const bool locked = node.lockedHands.count(h);
      for (size_t a = 0; a < actions; ++a) {
        float &r = regret[a * hands + h];
        r = (locked ? 0 : child[a][h] - values[h]) + r;
        r *= r > 0 ? alpha : 0.5;
      }
    }
    const auto updated = normalize(regret, actions, hands);
    for (size_t i = 0; i < updated.size(); ++i) {
      average[i] *= 0.9f;
      average[i] += updated[i] * weight;
    }
  }
  return values;
}

std::vector<float> RecursiveSolver::deal(const GameTreeNode &node, const Values &reach, uint64_t board, size_t row,
                                         const Pass &pass) {
  const auto &hero = ranges[pass.hero], &opponent = ranges[1 - pass.hero];
  // Cards that remain once the board and both hands are known.
  const int remaining = undealt.size() + __builtin_popcountll(initialBoard) - __builtin_popcountll(board) - 2;
  std::vector<Values> results(undealt.size());
#pragma omp parallel for schedule(dynamic, 1)
  for (int i = 0; i < int(undealt.size()); ++i) {
    const uint64_t card = uint64_t(1) << undealt[i];
    if (board & card)
      continue;
    Values next(opponent.size());
    for (size_t h = 0; h < next.size(); ++h)
      next[h] = opponent[h].mask() & card ? 0 : reach[h] / remaining;
    results[i] = play(*node.children[0], next, board | card, row * undealt.size() + i, pass);
  }
  // Card order, so the thread count cannot change a result.
  Values values(hero.size());
  for (const auto &result : results)
    for (size_t h = 0; h < result.size(); ++h)
      values[h] += result[h];
  return values;
}

std::vector<float> RecursiveSolver::fold(const GameTreeNode &node, const Values &reach, uint64_t board,
                                         int hero) const {
  const auto &mine = ranges[hero], &theirs = ranges[1 - hero];
  float card[52] = {}, total = 0;
  for (size_t h = 0; h < theirs.size(); ++h) {
    card[theirs[h].card1] += reach[h];
    card[theirs[h].card2] += reach[h];
    total += reach[h];
  }
  Values values(mine.size());
  for (size_t h = 0; h < mine.size(); ++h) {
    if (mine[h].mask() & board)
      continue;
    // Both card sums remove an opponent holding the same two cards.
    const int twin = same[hero][h];
    values[h] = node.payoff[hero] * (total - card[mine[h].card1] - card[mine[h].card2] + (twin < 0 ? 0 : reach[twin]));
  }
  return values;
}

std::vector<float> RecursiveSolver::showdown(const GameTreeNode &node, const Values &reach, uint64_t board,
                                             int hero) const {
  const auto &mine = ranks.getRiverCombos(hero, ranges[hero], board);
  const auto &theirs = ranks.getRiverCombos(1 - hero, ranges[1 - hero], board);
  const float stake = node.payoff[hero];
  Values values(ranges[hero].size());
  float card[52] = {}, total = 0;
  auto add = [&](const RiverComb &hand) {
    const float weight = reach[hand.reach_prob_index];
    total += weight;
    card[hand.card1] += weight;
    card[hand.card2] += weight;
  };
  size_t seen = 0;
  for (const auto &hand : mine) {
    while (seen < theirs.size() && theirs[seen].rank > hand.rank)
      add(theirs[seen++]);
    values[hand.reach_prob_index] = (total - card[hand.card1] - card[hand.card2]) * stake;
  }
  std::fill_n(card, 52, 0.f);
  total = 0;
  seen = theirs.size();
  for (size_t i = mine.size(); i-- > 0;) {
    const auto &hand = mine[i];
    while (seen > 0 && theirs[seen - 1].rank < hand.rank)
      add(theirs[--seen]);
    values[hand.reach_prob_index] -= (total - card[hand.card1] - card[hand.card2]) * stake;
  }
  return values;
}

std::vector<float> RecursiveSolver::average(const GameTreeNode &node, const std::vector<int> &dealt) const {
  size_t row = 0;
  uint64_t board = initialBoard;
  for (int card : dealt) {
    if (board >> card & 1)
      return {};
    board |= uint64_t(1) << card;
    row = row * undealt.size() + (std::find(undealt.begin(), undealt.end(), card) - undealt.begin());
  }
  const size_t actions = node.actions.size(), hands = ranges[node.player].size();
  return normalize(states[located.at(&node)].values.data() + (row * 2 + 1) * actions * hands, actions, hands);
}

void RecursiveSolver::checkpoint(std::ostream &out) const {
  for (const auto &s : states)
    saveBuffer(out, s.values.data(), s.values.size());
}
void RecursiveSolver::restore(std::istream &in, int) {
  for (auto &s : states)
    loadBuffer(in, s.values.data(), s.values.size());
}
} // namespace sui
