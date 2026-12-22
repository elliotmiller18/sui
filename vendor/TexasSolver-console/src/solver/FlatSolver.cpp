// Written for Sui by us. See FlatSolver.h and docs/solver-flat.md.
#include "solver/FlatSolver.h"
#include "nodes/ChanceNode.h"
#include "nodes/ShowdownNode.h"
#include "nodes/TerminalNode.h"
#include "tools/CheckpointBuffer.h"
#include <algorithm>
#include <cmath>
#include <cstring>
#include <map>
#include <omp.h>
#include <stdexcept>
#include <type_traits>
namespace sui {
namespace {
#if defined(__aarch64__)
using Half = __fp16;
#else
using Half = _Float16;
#endif
using V = float __attribute__((ext_vector_type(4)));
using HalfV = Half __attribute__((ext_vector_type(4)));
using IntV = int32_t __attribute__((ext_vector_type(4)));
using WordV = uint32_t __attribute__((ext_vector_type(4)));
using ByteV = uint8_t __attribute__((ext_vector_type(4)));
inline V load(const float *p) {
  V v;
  memcpy(&v, p, sizeof(v));
  return v;
}
inline V load(const Half *p) {
  HalfV v;
  memcpy(&v, p, sizeof(v));
  return __builtin_convertvector(v, V);
}
inline V load(const uint8_t *p) {
  ByteV v;
  memcpy(&v, p, sizeof(v));
  return __builtin_convertvector(v, V);
}
inline void store(float *p, V v) { memcpy(p, &v, sizeof(v)); }
inline void store(Half *p, V v) {
  // Regrets are scaled to fit. Saturate rather than reach infinity.
  const HalfV h = __builtin_convertvector(v < 65000.f ? v : V(65000.f), HalfV);
  memcpy(p, &h, sizeof(h));
}
inline V positive(V v) { return v > 0.f ? v : V(0.f); }
// Divide by a sum that may be zero; the caller selects the uniform mix then.
inline V nonzero(V sum) { return sum == 0.f ? V(1.f) : sum; }
inline void transpose(V &a, V &b, V &c, V &d) {
  const V t0 = __builtin_shufflevector(a, b, 0, 4, 2, 6), t1 = __builtin_shufflevector(a, b, 1, 5, 3, 7);
  const V t2 = __builtin_shufflevector(c, d, 0, 4, 2, 6), t3 = __builtin_shufflevector(c, d, 1, 5, 3, 7);
  a = __builtin_shufflevector(t0, t2, 0, 1, 4, 5);
  b = __builtin_shufflevector(t1, t3, 0, 1, 4, 5);
  c = __builtin_shufflevector(t0, t2, 2, 3, 6, 7);
  d = __builtin_shufflevector(t1, t3, 2, 3, 6, 7);
}

// ---- Leaves. N groups of four leaves are scored in one pass. ----
constexpr size_t maxHands = 1326 + 4;
template <int N> struct Lanes {
  V w[maxHands][N], p[maxHands + 1][N], q[2 * maxHands + 56][N];
};
template <int N> void interleave(const float *const *reach, size_t n, V (*w)[N]) {
  for (int g = 0; g < N; ++g) {
    const float *const *r = reach + 4 * g;
    for (size_t i = 0; i < n; i += 4) {
      V a = load(r[0] + i), b = load(r[1] + i), c = load(r[2] + i), d = load(r[3] + i);
      transpose(a, b, c, d);
      w[i][g] = a;
      w[i + 1][g] = b;
      w[i + 2][g] = c;
      w[i + 3][g] = d;
    }
  }
}
template <int N> inline void deinterleave(V (*v)[N], float *const *out, size_t h) {
  for (int g = 0; g < N; ++g) {
    transpose(v[0][g], v[1][g], v[2][g], v[3][g]);
    for (int k = 0; k < 4; ++k)
      store(out[4 * g + k] + h, v[k][g]);
  }
}
// s: opponent weight each hand beats minus the weight that beats it.
// m: all opponent weight compatible with the hand. Payoffs scale both later.
template <int N>
__attribute__((noinline)) void scoreShowdowns(const Side &hero, const Side &opp, const float *const *reach,
                                              float *const *s, float *const *m, Lanes<N> &L) {
  const size_t K = opp.hands(), H = hero.hands();
  interleave<N>(reach, K, L.w);
  for (int c = 0; c < 52; ++c)
    for (int g = 0; g < N; ++g)
      L.q[opp.start[c]][g] = V(0.f);
  V total[N];
  for (int g = 0; g < N; ++g)
    L.p[0][g] = total[g] = V(0.f);
  const uint16_t *q1 = opp.q1.data(), *q2 = opp.q2.data();
  for (size_t i = 0; i < K; ++i)
    for (int g = 0; g < N; ++g) {
      const V w = L.w[i][g];
      total[g] += w;
      L.p[i + 1][g] = total[g];
      L.q[q1[i]][g] = L.q[q1[i] - 1][g] + w;
      L.q[q2[i]][g] = L.q[q2[i] - 1][g] + w;
    }
  const HeroRef *ref = hero.ref.data();
  const int16_t *same = hero.same.data();
  for (size_t h = 0; h < H; h += 4) {
    V a[4][N], b[4][N];
    for (size_t k = 0; k < 4; ++k) {
      const size_t at = std::min(h + k, H - 1);
      const HeroRef &x = ref[at];
      const int twin = same[at];
      for (int g = 0; g < N; ++g) {
        // Both card lists remove an opponent holding the same two cards.
        const V all = total[g] - L.q[x.ta][g] - L.q[x.tb][g];
        const V weaker = L.p[x.lo][g] - L.q[x.a0][g] - L.q[x.b0][g];
        const V weakerOrTied = L.p[x.hi][g] - L.q[x.a1][g] - L.q[x.b1][g];
        a[k][g] = weaker + (weakerOrTied - all);
        b[k][g] = all + (twin < 0 ? V(0.f) : L.w[twin][g]);
      }
    }
    deinterleave<N>(a, s, h);
    deinterleave<N>(b, m, h);
  }
}
template <int N>
__attribute__((noinline)) void scoreFolds(const Side &hero, const Side &opp, const float *const *reach, float *const *m,
                                          Lanes<N> &L) {
  const size_t K = opp.hands(), H = hero.hands();
  interleave<N>(reach, K, L.w);
  V card[52][N], total[N];
  for (int g = 0; g < N; ++g) {
    total[g] = V(0.f);
    for (auto &c : card)
      c[g] = V(0.f);
  }
  for (size_t i = 0; i < K; ++i)
    for (int g = 0; g < N; ++g) {
      const V w = L.w[i][g];
      total[g] += w;
      card[opp.c1[i]][g] += w;
      card[opp.c2[i]][g] += w;
    }
  for (size_t h = 0; h < H; h += 4) {
    V b[4][N];
    for (size_t k = 0; k < 4; ++k) {
      const size_t at = std::min(h + k, H - 1);
      const int twin = hero.same[at];
      for (int g = 0; g < N; ++g)
        b[k][g] = total[g] - card[hero.c1[at]][g] - card[hero.c2[at]][g] + (twin < 0 ? V(0.f) : L.w[twin][g]);
    }
    deinterleave<N>(b, m, h);
  }
}

// ---- Decisions. Every column is padded to whole groups of four hands. ----
template <int A, typename T> inline V currentWeights(const T *regret, size_t n, size_t h, V (&w)[A]) {
  V sum = V(0.f);
  for (int a = 0; a < A; ++a) {
    w[a] = positive(load(regret + a * n + h));
    sum += w[a];
  }
  return sum;
}
template <int A, typename U> inline V averageWeights(const U *average, size_t n, size_t h, V (&w)[A]) {
  if constexpr (std::is_same_v<U, uint8_t>) {
    // A-1 cumulative thresholds. The last one is always 255.
    V previous = V(0.f);
    for (int a = 0; a < A; ++a) {
      const V bound = a + 1 == A ? V(255.f) : load(average + a * n + h);
      w[a] = bound - previous;
      previous = bound;
    }
    return V(255.f);
  } else {
    V sum = V(0.f);
    for (int a = 0; a < A; ++a) {
      w[a] = load(average + a * n + h);
      sum += w[a];
    }
    return sum;
  }
}
// Split opponent reach between children. Returns the children still reached.
template <int A, typename Weights>
__attribute__((noinline)) unsigned split(Weights weights, size_t n, const float *reach, float *out) {
  const float uniform = 1.f / A;
  IntV any[A];
  for (auto &x : any)
    x = IntV(0);
  for (size_t h = 0; h < n; h += 4) {
    V w[A];
    const V r = load(reach + h), sum = weights(h, w), scale = r / nonzero(sum);
    for (int a = 0; a < A; ++a) {
      const V y = sum == 0.f ? r * uniform : w[a] * scale;
      store(out + a * n + h, y);
      any[a] |= (y != 0.f);
    }
  }
  unsigned mask = 0;
  for (int a = 0; a < A; ++a)
    mask |= unsigned((any[a][0] | any[a][1] | any[a][2] | any[a][3]) != 0) << a;
  return mask;
}
struct In {
  const float *v;
  float scale;
};
struct Update {
  float alpha, weight, unit, step;
  uint32_t seed;
};
// One pass per hand: expected value under the current strategy, discounted
// regrets, then the running average of the new strategy.
template <int A, typename T, typename U>
__attribute__((noinline)) void learn(T *__restrict regret, U *__restrict average, size_t n, const In *in,
                                     float *__restrict out, const Update &u) {
  const float uniform = 1.f / A;
  for (size_t h = 0; h < n; h += 4) {
    V r[A], v[A], w[A], sum = V(0.f), expected = V(0.f);
    for (int a = 0; a < A; ++a) {
      r[a] = load(regret + a * n + h);
      v[a] = load(in[a].v + h) * in[a].scale;
      w[a] = positive(r[a]);
      sum += w[a];
    }
    V inverse = 1.f / nonzero(sum);
    for (int a = 0; a < A; ++a)
      expected += (sum == 0.f ? V(uniform) : w[a] * inverse) * v[a];
    store(out + h, expected);
    sum = V(0.f);
    for (int a = 0; a < A; ++a) {
      V x = r[a] + (v[a] - expected) * u.unit;
      x = x > 0.f ? x * u.alpha : x * 0.5f;
      store(regret + a * n + h, x);
      w[a] = positive(x);
      sum += w[a];
    }
    if constexpr (std::is_same_v<U, uint8_t>) {
      // One rounding offset for all thresholds of a hand keeps them ordered.
      // Vary it by hand, board and iteration to avoid sticking.
      WordV bits = u.seed + (WordV{0, 1, 2, 3} + uint32_t(h)) * 0xc2b2ae35u;
      bits = (bits ^ (bits >> 16)) * 0x7feb352du;
      const V dither = __builtin_convertvector(bits >> 16, V) * (1.f / 65536);
      inverse = 1.f / nonzero(sum);
      V prefix = V(0.f);
      for (int a = 0; a + 1 < A; ++a) {
        U *p = average + a * n + h;
        prefix += w[a];
        const V share = sum == 0.f ? V(float(a + 1) / A) : prefix * inverse;
        const V value = (1.f - u.step) * load(p) + (255.f * u.step) * share + dither;
        const ByteV q = __builtin_convertvector(value > 255.f ? V(255.f) : value, ByteV);
        memcpy(p, &q, sizeof(q));
      }
    } else {
      inverse = u.weight / nonzero(sum);
      for (int a = 0; a < A; ++a) {
        U *p = average + a * n + h;
        store(p, load(p) * 0.9f + (sum == 0.f ? V(uniform * u.weight) : w[a] * inverse));
      }
    }
  }
}
template <int A, typename U> void follow(const U *average, bool trained, size_t n, const In *in, float *out) {
  for (size_t h = 0; h < n; h += 4) {
    V w[A], expected = V(0.f), sum = averageWeights<A>(average, n, h, w);
    if (!trained)
      sum = V(0.f);
    const V inverse = 1.f / nonzero(sum);
    for (int a = 0; a < A; ++a)
      expected += (sum == 0.f ? V(1.f / A) : w[a] * inverse) * load(in[a].v + h) * in[a].scale;
    store(out + h, expected);
  }
}
void combine(bool best, size_t n, const In *in, int actions, float *__restrict out) {
  for (size_t h = 0; h < n; ++h)
    out[h] = in[0].v[h] * in[0].scale;
  for (int a = 1; a < actions; ++a) {
    const float *v = in[a].v;
    const float scale = in[a].scale;
    if (best)
      for (size_t h = 0; h < n; ++h) {
        const float x = v[h] * scale;
        out[h] = x > out[h] ? x : out[h];
      }
    else
      for (size_t h = 0; h < n; ++h)
        out[h] += v[h] * scale;
  }
}
template <int A = 1, typename F> void withActions(int actions, F f) {
  if constexpr (A > FlatSolver::maxActions)
    throw std::runtime_error("Flat solver: unsupported action count");
  else if (actions == A)
    f(std::integral_constant<int, A>{});
  else
    withActions<A + 1>(actions, f);
}

int relabel(int card, const Suits &s) { return card / 4 * 4 + s[card % 4]; }
uint64_t relabel(uint64_t board, const Suits &s) {
  uint64_t out = 0;
  for (; board; board &= board - 1)
    out |= 1ULL << relabel(__builtin_ctzll(board), s);
  return out;
}
struct Hand {
  uint16_t rank, index;
  uint8_t c1, c2;
};
std::unique_ptr<Board> makeBoard(const std::vector<Hand> hands[2], bool river) {
  auto board = std::make_unique<Board>();
  for (int p = 0; p < 2; ++p) {
    auto &t = board->side[p];
    int count[52] = {};
    for (auto &h : hands[p]) {
      t.index.push_back(h.index);
      t.c1.push_back(h.c1);
      t.c2.push_back(h.c2);
      ++count[h.c1];
      ++count[h.c2];
    }
    // Each card's prefix list starts with a zero, so "slot - 1" always exists.
    int at = 0;
    for (int c = 0; c < 52; ++c) {
      t.start[c] = at;
      at += count[c] + 1;
    }
    t.start[52] = at;
    if (!river)
      continue;
    uint16_t slot[52];
    std::copy_n(t.start, 52, slot);
    for (auto &h : hands[p]) {
      t.q1.push_back(++slot[h.c1]);
      t.q2.push_back(++slot[h.c2]);
    }
  }
  for (int p = 0; p < 2; ++p) {
    auto &t = board->side[p];
    const auto &o = board->side[1 - p];
    const auto &theirs = hands[1 - p];
    std::vector<int16_t> at(52 * 52, -1);
    for (size_t j = 0; j < theirs.size(); ++j)
      at[theirs[j].c1 * 52 + theirs[j].c2] = at[theirs[j].c2 * 52 + theirs[j].c1] = j;
    uint16_t lo[52], hi[52];
    std::copy_n(o.start, 52, lo);
    std::copy_n(o.start, 52, hi);
    size_t i = 0, j = 0;
    for (auto &h : hands[p]) {
      t.same.push_back(at[h.c1 * 52 + h.c2]);
      if (!river)
        continue;
      // Larger rank numbers are weaker hands, and both lists start weakest.
      while (i < theirs.size() && theirs[i].rank > h.rank) {
        ++lo[theirs[i].c1];
        ++lo[theirs[i].c2];
        ++i;
      }
      while (j < theirs.size() && theirs[j].rank >= h.rank) {
        ++hi[theirs[j].c1];
        ++hi[theirs[j].c2];
        ++j;
      }
      t.ref.push_back({uint16_t(i), uint16_t(j), lo[h.c1], hi[h.c1], lo[h.c2], hi[h.c2],
                       uint16_t(o.start[h.c1 + 1] - 1), uint16_t(o.start[h.c2 + 1] - 1)});
    }
  }
  return board;
}
} // namespace

// ---- Setup ----
bool FlatSolver::supports(GameTreeNode &node) {
  if (node.getType() == GameTreeNode::CHANCE)
    return supports(*static_cast<ChanceNode &>(node).getChildren());
  if (node.getType() == GameTreeNode::SHOWDOWN) {
    auto &s = static_cast<ShowdownNode &>(node);
    // The tree stores chips as float32, so called bets can differ by a step.
    for (int p = 0; p < 2; ++p) {
      const double win = s.get_payoffs(ShowdownNode::NOTTIE, p, p), loss = s.get_payoffs(ShowdownNode::NOTTIE, 1 - p, p);
      const double slack = 1e-6 * std::max(1.0, std::abs(win));
      if (std::abs(win + loss) > slack || std::abs(s.get_payoffs(ShowdownNode::TIE, -1, p)) > slack)
        return false;
    }
    return true;
  }
  if (node.getType() != GameTreeNode::ACTION)
    return true;
  auto &children = static_cast<ActionNode &>(node).getChildrens();
  return !children.empty() && children.size() <= size_t(maxActions) &&
         std::all_of(children.begin(), children.end(), [](auto &child) { return supports(*child); });
}
FlatSolver::FlatSolver(GameTreeNode &tree, const std::vector<std::vector<PrivateCards>> &r,
                       const std::vector<int> &initial, const std::vector<int> &deck, RiverRangeManager &ranks,
                       bool symmetry, bool compact)
    : ranges(r), deckSize(deck.size()), boardCards(initial.size()), compactRiver(compact) {
  uint64_t board = 0;
  for (int c : initial)
    board |= 1ULL << c;
  for (int p = 0; p < 2; ++p) {
    lookup[p].assign(52 * 52, -1);
    for (size_t i = 0; i < ranges[p].size(); ++i) {
      const auto &h = ranges[p][i];
      lookup[p][h.card1 * 52 + h.card2] = lookup[p][h.card2 * 52 + h.card1] = i;
    }
  }
  compile(top, {&tree}, boardCards);
  const auto symmetries = findSymmetries(board, symmetry);
  group = symmetries.size();
  buildBoards(initial, deck, ranks, symmetries);
  for (int p = 0; p < 2; ++p) {
    const auto &side = rows[0][0]->side[p];
    std::vector<int> position(ranges[p].size(), -1);
    for (size_t i = 0; i < side.hands(); ++i)
      position[side.index[i]] = i;
    // Rounding must not separate hands that only differ by a relabeling.
    // One twin supplies the values of all of them.
    for (size_t i = 0; i < side.hands(); ++i) {
      int first = i;
      for (const auto &s : symmetries)
        first = std::min(first, position[lookup[p][relabel(side.c1[i], s) * 52 + relabel(side.c2[i], s)]]);
      orbit[p].push_back(first);
    }
    for (auto &n : top.nodes)
      if (n.player == p)
        for (const auto &lock : n.src->lockedHands)
          if (position[lock.first] >= 0)
            n.locks.push_back({position[lock.first], &lock.second});
  }
  plan(top);
}
FlatSolver::~FlatSolver() = default;

FlatSolver::Ref FlatSolver::add(Forest &f, GameTreeNode &n, int hero, int slot, int &nodes, int &chances) {
  auto &pl = f.plan[hero];
  switch (n.getType()) {
  case GameTreeNode::SHOWDOWN: {
    const float win = static_cast<ShowdownNode &>(n).get_payoffs(ShowdownNode::NOTTIE, hero, hero);
    maxPayoff = std::max(maxPayoff, std::abs(win));
    auto it = std::find(pl.showdown.begin(), pl.showdown.end(), slot);
    if (it == pl.showdown.end())
      it = pl.showdown.insert(it, slot);
    return {Showdown, int(it - pl.showdown.begin()), win};
  }
  case GameTreeNode::TERMINAL: {
    const float payoff = static_cast<TerminalNode &>(n).payoff(hero);
    maxPayoff = std::max(maxPayoff, std::abs(payoff));
    return {Mass, slot, payoff}; // compile() replaces the slot by an output
  }
  case GameTreeNode::CHANCE: {
    const int id = chances++;
    if (hero == 0) {
      f.chance.push_back(static_cast<ChanceNode &>(n).getChildren().get());
      f.chanceSlot.push_back({});
    }
    f.chanceSlot[id][hero] = slot;
    return {Chance, id, 1.f};
  }
  default:
    break;
  }
  auto &action = static_cast<ActionNode &>(n);
  const int id = nodes++, A = action.getActions().size(), player = action.getPlayer();
  if (hero == 0) {
    Node node{};
    node.src = &action;
    node.player = player;
    node.actions = A;
    node.before = f.actions[player];
    node.order = f.count[player]++;
    f.actions[player] += A;
    f.nodes.push_back(std::move(node));
    located[&action] = {&f, id};
  }
  int first = slot;
  if (player != hero) {
    first = pl.slots;
    pl.slots += A;
  }
  f.nodes[id].slot[hero] = slot;
  f.nodes[id].out[hero] = first;
  for (int a = 0; a < A; ++a) {
    const Ref child = add(f, *action.getChildrens()[a], hero, player == hero ? slot : first + a, nodes, chances);
    f.nodes[id].child[hero][a] = child;
  }
  return {NodeValue, id, 1.f};
}
void FlatSolver::compile(Forest &f, const std::vector<GameTreeNode *> &roots, int cards) {
  f.depth = cards - boardCards;
  f.thresholds = compactRiver && cards == 5 && f.depth > 0;
  f.roots.resize(roots.size());
  for (int hero = 0; hero < 2; ++hero) {
    int nodes = 0, chances = 0;
    auto &pl = f.plan[hero];
    pl.slots = roots.size();
    for (size_t r = 0; r < roots.size(); ++r) {
      const Ref ref = add(f, *roots[r], hero, r, nodes, chances);
      f.roots[r][hero] = ref;
    }
    // A showdown already yields the total weight for its slot. Hero folding
    // and hero calling see the same reach, so those folds cost nothing extra.
    auto settle = [&](Ref &x) {
      if (x.kind != Mass)
        return;
      auto it = std::find(pl.showdown.begin(), pl.showdown.end(), x.id);
      if (it != pl.showdown.end()) {
        x.id = it - pl.showdown.begin();
        return;
      }
      it = std::find(pl.mass.begin(), pl.mass.end(), x.id);
      if (it == pl.mass.end())
        it = pl.mass.insert(it, x.id);
      x.id = pl.showdown.size() + (it - pl.mass.begin());
    };
    for (auto &n : f.nodes)
      for (int a = 0; a < n.actions; ++a)
        settle(n.child[hero][a]);
    for (auto &r : f.roots)
      settle(r[hero]);
  }
  if (f.chance.empty())
    return;
  if (cards == 3) {
    // Turn trees are separate jobs.
    for (size_t i = 0; i < f.chance.size(); ++i) {
      f.next.push_back({std::make_unique<Forest>(), {int(i)}});
      compile(*f.next.back().forest, {f.chance[i]}, 4);
    }
  } else {
    // All rivers under one turn tree are merged so their leaves fill lanes.
    std::vector<int> all(f.chance.size());
    for (size_t i = 0; i < all.size(); ++i)
      all[i] = i;
    f.next.push_back({std::make_unique<Forest>(), all});
    compile(*f.next.back().forest, f.chance, 5);
  }
}
// Suit relabelings that change neither the board, a range nor a node lock.
std::vector<Suits> FlatSolver::findSymmetries(uint64_t board, bool enabled) const {
  std::vector<Suits> found;
  Suits s{0, 1, 2, 3};
  do {
    const bool identity = s == Suits{0, 1, 2, 3};
    bool valid = identity || (enabled && relabel(board, s) == board);
    if (!identity) {
      auto image = [&](int p, size_t i) {
        const auto &h = ranges[p][i];
        return lookup[p][relabel(h.card1, s) * 52 + relabel(h.card2, s)];
      };
      for (int p = 0; p < 2 && valid; ++p)
        for (size_t i = 0; i < ranges[p].size() && valid; ++i) {
          const int j = image(p, i);
          valid = j >= 0 && ranges[p][j].weight == ranges[p][i].weight;
        }
      for (const auto &n : top.nodes) {
        const auto &locks = n.src->lockedHands;
        for (auto it = locks.begin(); valid && it != locks.end(); ++it) {
          const auto twin = locks.find(image(n.player, it->first));
          valid = twin != locks.end() && twin->second == it->second;
        }
      }
    }
    if (valid)
      found.push_back(s);
  } while (std::next_permutation(s.begin(), s.end()));
  return found;
}
void FlatSolver::buildBoards(const std::vector<int> &initial, const std::vector<int> &deck, RiverRangeManager &ranks,
                             const std::vector<Suits> &symmetries) {
  uint64_t start = 0;
  for (int c : initial)
    start |= 1ULL << c;
  auto build = [&](uint64_t board) {
    std::vector<Hand> hands[2];
    const bool river = __builtin_popcountll(board) == 5;
    for (int p = 0; p < 2; ++p) {
      if (river) {
        for (auto &h : ranks.getRiverCombos(p, ranges[p], board).entry->compact)
          hands[p].push_back({h.rank, h.reach_prob_index, h.card1, h.card2});
        continue;
      }
      for (size_t i = 0; i < ranges[p].size(); ++i) {
        const auto &h = ranges[p][i];
        if (!((1ULL << h.card1 | 1ULL << h.card2) & board))
          hands[p].push_back({0, uint16_t(i), uint8_t(h.card1), uint8_t(h.card2)});
      }
    }
    return makeBoard(hands, river);
  };
  owned.push_back(build(start));
  rows.push_back({owned.back().get()});
  // Equivalent cards must respect the order of the deal: a relabeling has to
  // preserve every earlier street, not only the current set of cards.
  struct Row {
    uint64_t board;
    std::vector<Suits> keep;
  };
  std::vector<Row> current{{start, symmetries}};
  std::map<uint64_t, const Board *> cache; // turn-river order does not matter
  for (int cards = boardCards; cards < 5; ++cards) {
    const auto &parents = rows.back();
    deals.emplace_back(current.size());
    std::vector<Row> following;
    for (size_t r = 0; r < current.size(); ++r) {
      uint64_t seen = current[r].board;
      for (int c : deck) {
        if (seen >> c & 1)
          continue;
        Row row{current[r].board | 1ULL << c, {}};
        Deal deal{};
        deal.row = following.size();
        deal.card = c;
        seen |= 1ULL << c;
        for (const auto &s : current[r].keep) {
          const int other = relabel(c, s);
          if (other == c)
            row.keep.push_back(s);
          else if (!(seen >> other & 1)) {
            seen |= 1ULL << other;
            deal.images.push_back({other, s});
          }
        }
        following.push_back(std::move(row));
        deals.back()[r].push_back(std::move(deal));
      }
    }
    std::vector<uint64_t> fresh;
    for (auto &f : following)
      if (cache.emplace(f.board, nullptr).second)
        fresh.push_back(f.board);
    std::vector<std::unique_ptr<Board>> made(fresh.size());
#pragma omp parallel for schedule(dynamic, 4)
    for (int i = 0; i < int(fresh.size()); ++i)
      made[i] = build(fresh[i]);
    for (size_t i = 0; i < fresh.size(); ++i) {
      cache[fresh[i]] = made[i].get();
      owned.push_back(std::move(made[i]));
    }
    std::vector<const Board *> boards;
    for (auto &f : following)
      boards.push_back(cache[f.board]);
    for (size_t r = 0; r < current.size(); ++r)
      for (int p = 0; p < 2; ++p) {
        const auto &parent = parents[r]->side[p];
        std::vector<uint16_t> position(ranges[p].size(), 0);
        for (size_t i = 0; i < parent.hands(); ++i)
          position[parent.index[i]] = i;
        for (auto &deal : deals.back()[r]) {
          deal.board = boards[deal.row];
          const auto &side = deal.board->side[p];
          for (int h : side.index)
            deal.from[p].push_back(position[h]);
          for (const auto &image : deal.images) {
            std::vector<uint16_t> to;
            for (size_t i = 0; i < side.hands(); ++i)
              to.push_back(position[lookup[p][relabel(side.c1[i], image.second) * 52 + relabel(side.c2[i], image.second)]]);
            deal.copies[p].push_back(std::move(to));
          }
        }
      }
    rows.push_back(std::move(boards));
    current = std::move(following);
  }
}
void FlatSolver::plan(Forest &f) {
  const size_t width = f.depth ? sizeof(Half) : sizeof(float);
  for (const Board *b : rows[f.depth]) {
    size_t size = 0;
    for (int p = 0; p < 2; ++p) {
      const size_t hands = b->side[p].padded(), full = f.actions[p] * hands * width;
      const size_t averages = f.thresholds ? (f.actions[p] - f.count[p]) * hands : full;
      size += full + averages;
      saved += full - averages;
    }
    f.base.push_back(f.bytes);
    f.bytes += (size + 15) & ~size_t(15);
  }
  bytes += f.bytes;
  for (auto &n : f.next)
    plan(*n.forest);
}
void FlatSolver::allocate(Forest &f) {
  // The system supplies zeroed pages as workers first touch them.
  f.state = static_cast<unsigned char *>(calloc(std::max<size_t>(1, f.bytes), 1));
  if (!f.state)
    throw std::bad_alloc();
  for (auto &n : f.next)
    allocate(*n.forest);
}
void FlatSolver::allocate() { allocate(top); }

// Calls use(regrets, averages) with this node's columns for one board.
template <class F> void FlatSolver::withState(const Forest &f, const Node &n, int row, const Board &b, F use) const {
  const size_t hands[2] = {b.side[0].padded(), b.side[1].padded()};
  const size_t before = (n.player ? f.actions[0] * hands[0] : 0) + n.before * hands[n.player];
  const size_t all = f.actions[0] * hands[0] + f.actions[1] * hands[1];
  auto *block = f.state + f.base[row];
  if (!f.depth) {
    auto *state = reinterpret_cast<float *>(block);
    use(state + before, state + all + before);
    return;
  }
  auto *state = reinterpret_cast<Half *>(block);
  if (!f.thresholds) {
    use(state + before, state + all + before);
    return;
  }
  const size_t earlier = (n.player ? (f.actions[0] - f.count[0]) * hands[0] : 0) + (n.before - n.order) * hands[n.player];
  use(state + before, reinterpret_cast<uint8_t *>(state + all) + earlier);
}

// ---- Traversal ----
void FlatSolver::prepare(const Forest &f, Frame &x, const Board &b, int hero) const {
  const auto &pl = f.plan[hero];
  x.sh = b.side[hero].padded();
  x.sk = b.side[1 - hero].padded();
  const size_t pad = std::max(x.sh, x.sk), masses = pl.showdown.size() + pl.mass.size();
  const size_t want =
      pl.slots * x.sk + (pl.showdown.size() + masses + f.nodes.size() + f.chance.size()) * x.sh + 2 * pad;
  if (x.store.size() < want)
    x.store.resize(want);
  x.reach = x.store.data();
  x.S = x.reach + pl.slots * x.sk;
  x.M = x.S + pl.showdown.size() * x.sh;
  x.value = x.M + masses * x.sh;
  x.chance = x.value + f.nodes.size() * x.sh;
  x.zero = x.chance + f.chance.size() * x.sh;
  x.sink = x.zero + pad;
  std::fill_n(x.zero, pad, 0.f);
  x.alive.assign(pl.slots, 0);
}
void FlatSolver::down(const Forest &f, Frame &x, const Board &b, int row, const Rates &r) const {
  const int hero = r.hero;
  const auto &pl = f.plan[hero];
  const auto &me = b.side[hero], &opp = b.side[1 - hero];
  for (const auto &n : f.nodes) {
    if (n.player == hero || !x.alive[n.slot[hero]])
      continue;
    const float *in = x.reach + n.slot[hero] * x.sk;
    float *out = x.reach + n.out[hero] * x.sk;
    unsigned mask = 0;
    withState(f, n, row, b, [&](auto *regret, auto *average) {
      withActions(n.actions, [&](auto count) {
        constexpr int A = decltype(count)::value;
        const size_t K = x.sk;
        if (r.mode == Train)
          mask = split<A>([=](size_t h, V(&w)[A]) { return currentWeights<A>(regret, K, h, w); }, K, in, out);
        else
          mask = split<A>(
              [=, any = trained > 0](size_t h, V(&w)[A]) {
                const V sum = averageWeights<A>(average, K, h, w);
                return any ? sum : V(0.f);
              },
              K, in, out);
      });
    });
    for (const auto &lock : n.locks)
      for (int a = 0; a < n.actions; ++a)
        out[a * x.sk + lock.position] = in[lock.position] * (*lock.mix)[a];
    if (!n.locks.empty()) {
      mask = 0;
      for (int a = 0; a < n.actions; ++a)
        mask |= unsigned(std::any_of(out + a * x.sk, out + (a + 1) * x.sk, [](float w) { return w != 0; })) << a;
    }
    for (int a = 0; a < n.actions; ++a)
      x.alive[n.out[hero] + a] = mask >> a & 1;
  }
  static thread_local std::unique_ptr<Lanes<1>> narrow;
  static thread_local std::unique_ptr<Lanes<2>> wide;
  if (!narrow) {
    narrow = std::make_unique<Lanes<1>>();
    wide = std::make_unique<Lanes<2>>();
  }
  const float *in[8];
  float *s[8], *m[8];
  int k = 0;
  auto flush = [&](bool showdown) {
    if (!k)
      return;
    const bool two = k > 4;
    for (int j = k; j < (two ? 8 : 4); ++j) {
      in[j] = x.zero;
      s[j] = m[j] = x.sink;
    }
    if (showdown && two)
      scoreShowdowns<2>(me, opp, in, s, m, *wide);
    else if (showdown)
      scoreShowdowns<1>(me, opp, in, s, m, *narrow);
    else if (two)
      scoreFolds<2>(me, opp, in, m, *wide);
    else
      scoreFolds<1>(me, opp, in, m, *narrow);
    k = 0;
  };
  // Leaves nobody reaches are worth exactly zero.
  for (size_t i = 0; i < pl.showdown.size(); ++i) {
    float *weights = x.S + i * x.sh, *mass = x.M + i * x.sh;
    if (!x.alive[pl.showdown[i]]) {
      std::fill_n(weights, x.sh, 0.f);
      std::fill_n(mass, x.sh, 0.f);
      continue;
    }
    in[k] = x.reach + pl.showdown[i] * x.sk;
    s[k] = weights;
    m[k] = mass;
    if (++k == 8)
      flush(true);
  }
  flush(true);
  for (size_t i = 0; i < pl.mass.size(); ++i) {
    float *mass = x.M + (pl.showdown.size() + i) * x.sh;
    if (!x.alive[pl.mass[i]]) {
      std::fill_n(mass, x.sh, 0.f);
      continue;
    }
    in[k] = x.reach + pl.mass[i] * x.sk;
    m[k] = mass;
    if (++k == 8)
      flush(false);
  }
  flush(false);
}
void FlatSolver::up(const Forest &f, Frame &x, const Board &b, int row, const Rates &r) const {
  const int hero = r.hero;
  const size_t H = x.sh;
  const Update update{r.alpha, r.weight, r.unit[f.depth], r.step,
                      uint32_t(r.iteration) * 0x9e3779b9u + uint32_t(row) * 0x85ebca6bu};
  for (size_t i = f.nodes.size(); i-- > 0;) {
    const auto &n = f.nodes[i];
    In in[maxActions];
    float *out = x.value + i * H;
    for (int a = 0; a < n.actions; ++a) {
      const Ref &c = n.child[hero][a];
      const float *from = c.kind == NodeValue ? x.value : c.kind == Showdown ? x.S : c.kind == Mass ? x.M : x.chance;
      in[a] = {from + c.id * H, c.scale};
    }
    if (n.player != hero) {
      combine(false, H, in, n.actions, out);
      continue;
    }
    auto locked = [&](int position, const std::vector<float> &mix) {
      float value = 0;
      for (int a = 0; a < n.actions; ++a)
        value += mix[a] * (in[a].v[position] * in[a].scale);
      out[position] = value;
    };
    if (r.mode == BestResponse) {
      combine(true, H, in, n.actions, out);
      for (const auto &lock : n.locks)
        locked(lock.position, *lock.mix);
      continue;
    }
    withState(f, n, row, b, [&](auto *regret, auto *average) {
      withActions(n.actions, [&](auto count) {
        constexpr int A = decltype(count)::value;
        if (r.mode == Train)
          learn<A>(regret, average, H, in, out, update);
        else
          follow<A>(average, trained > 0, H, in, out);
      });
      // A fixed mix has nothing to learn. Its value still guides earlier play.
      if constexpr (std::is_same_v<decltype(average), float *>)
        for (const auto &lock : n.locks) {
          locked(lock.position, *lock.mix);
          if (r.mode == Train)
            for (int a = 0; a < n.actions; ++a) {
              regret[a * H + lock.position] = 0;
              average[a * H + lock.position] = (*lock.mix)[a];
            }
        }
    });
  }
}
// Solve one next card for some of the parent's chance leaves. Add each leaf's
// value, and those of its suit-equivalent copies, in the parent's hand order.
void FlatSolver::solve(const Forest &parent, const Frame &px, const Forest::Next &n, const Deal &d, const Rates &r,
                       float *out, size_t stride) const {
  static thread_local Frame frames[3];
  const Forest &f = *n.forest;
  const Board &b = *d.board;
  Frame &x = frames[f.depth];
  prepare(f, x, b, r.hero);
  const auto &from = d.from[1 - r.hero], &to = d.from[r.hero];
  // Cards that remain once the board and both hands are known.
  const float scale = 1.f / (deckSize - (boardCards + parent.depth) - 2);
  for (size_t j = 0; j < n.leaves.size(); ++j) {
    const int slot = parent.chanceSlot[n.leaves[j]][r.hero];
    if (!px.alive[slot])
      continue;
    const float *in = px.reach + slot * px.sk;
    float *reach = x.reach + j * x.sk;
    bool any = false;
    for (size_t i = 0; i < from.size(); ++i) {
      reach[i] = in[from[i]] * scale;
      any |= reach[i] != 0.f;
    }
    std::fill(reach + from.size(), reach + x.sk, 0.f);
    x.alive[j] = any;
  }
  down(f, x, b, d.row, r);
  next(f, x, d.row, r);
  up(f, x, b, d.row, r);
  for (size_t j = 0; j < n.leaves.size(); ++j) {
    const Ref &c = f.roots[j][r.hero];
    const float *v = (c.kind == NodeValue ? x.value : c.kind == Showdown ? x.S : x.chance) + c.id * x.sh;
    float *values = out + n.leaves[j] * stride;
    for (size_t i = 0; i < to.size(); ++i)
      values[to[i]] += v[i] * c.scale;
    for (const auto &copy : d.copies[r.hero])
      for (size_t i = 0; i < copy.size(); ++i)
        values[copy[i]] += v[i] * c.scale;
  }
}
void FlatSolver::next(const Forest &f, Frame &x, int row, const Rates &r) const {
  if (f.chance.empty())
    return;
  const size_t size = f.chance.size() * x.sh;
  std::fill_n(x.chance, size, 0.f);
  const auto &cards = deals[f.depth][row];
  if (f.depth) {
    for (const auto &n : f.next)
      for (const auto &d : cards)
        solve(f, x, n, d, r, x.chance, x.sh);
    return;
  }
  // One job per betting line and card, largest lines first. Sums are taken in
  // card order afterwards, even with one worker, so the thread count cannot
  // change a result.
  std::vector<std::pair<size_t, int>> order;
  for (size_t i = 0; i < f.next.size(); ++i) {
    size_t work = f.next[i].forest->nodes.size();
    for (auto &c : f.next[i].forest->next)
      work += 48 * (c.forest->nodes.size() + 1);
    order.push_back({work, int(i)});
  }
  std::stable_sort(order.begin(), order.end(), [](auto &a, auto &b) { return a.first > b.first; });
  const int jobs = order.size() * cards.size();
  results.assign(cards.size() * size, 0.f);
#pragma omp parallel for schedule(dynamic, 1)
  for (int j = 0; j < jobs; ++j) {
    const size_t c = j % cards.size();
    solve(f, x, f.next[order[j / cards.size()].second], cards[c], r, results.data() + c * size, x.sh);
  }
  for (size_t c = 0; c < cards.size(); ++c)
    for (size_t i = 0; i < size; ++i)
      x.chance[i] += results[c * size + i];
}
std::vector<float> FlatSolver::run(Mode mode, int hero, int iteration, const Visit *visit) {
  Rates r{};
  r.mode = mode;
  r.hero = hero;
  r.iteration = iteration;
  if (mode == Train) {
    const double a = std::pow(double(iteration), 1.5);
    r.alpha = a / (1 + a);
    // Every average has the same total weight after a given iteration.
    double total = 0;
    for (int i = 1; i <= iteration; ++i) {
      const double t = double(i) / (i + 1);
      r.weight = t * t;
      total = 0.9 * total + r.weight;
    }
    r.step = r.weight / total;
    // Map the largest possible one-iteration regret to 256 in half precision.
    double reach = 0;
    for (const auto &h : ranges[1 - hero])
      reach += h.weight;
    double unit = 256 / std::max(1e-30, maxPayoff * reach);
    r.unit[0] = 1;
    for (int d = 1; d < 3; ++d)
      r.unit[d] = unit *= deckSize - (boardCards + d - 1) - 2;
  }
  const Board &b = *rows[0][0];
  const auto &opp = b.side[1 - hero].index, &me = b.side[hero].index;
  Frame &x = root;
  prepare(top, x, b, hero);
  std::fill_n(x.reach, x.sk, 0.f);
  for (size_t i = 0; i < opp.size(); ++i)
    x.reach[i] = ranges[1 - hero][opp[i]].weight;
  x.alive[0] = 1;
  down(top, x, b, 0, r);
  next(top, x, 0, r);
  if (group > 1) {
    const auto &twin = orbit[hero];
    auto unify = [&](float *values, size_t columns) {
      for (size_t c = 0; c < columns; ++c, values += x.sh)
        for (size_t i = 0; i < twin.size(); ++i)
          values[i] = values[twin[i]];
    };
    const auto &pl = top.plan[hero];
    unify(x.S, pl.showdown.size());
    unify(x.M, pl.showdown.size() + pl.mass.size());
    unify(x.chance, top.chance.size());
  }
  up(top, x, b, 0, r);
  if (mode == Train)
    trained = iteration;
  std::vector<float> out(ranges[hero].size());
  const float *v = x.value + top.roots[0][hero].id * x.sh;
  for (size_t i = 0; i < me.size(); ++i)
    out[me[i]] = v[i];
  if (!visit)
    return out;
  for (size_t n = 0; n < top.nodes.size(); ++n) {
    if (top.nodes[n].player != hero)
      continue;
    std::vector<float> value(ranges[hero].size()), reach(ranges[1 - hero].size());
    const int slot = top.nodes[n].slot[hero];
    for (size_t i = 0; i < me.size(); ++i)
      value[me[i]] = x.value[n * x.sh + i];
    if (x.alive[slot])
      for (size_t i = 0; i < opp.size(); ++i)
        reach[opp[i]] = x.reach[slot * x.sk + i];
    (*visit)(*top.nodes[n].src, value, reach);
  }
  return out;
}

// ---- Export and checkpoints ----
std::vector<float> FlatSolver::average(const ActionNode &node, const std::vector<int> &dealt) const {
  const auto &where = located.at(&node);
  const Forest &f = *where.first;
  const Node &n = f.nodes[where.second];
  const size_t full = ranges[n.player].size();
  std::vector<float> out(n.actions * full, 1.f / n.actions);
  if (!trained || dealt.size() != size_t(f.depth))
    return out;
  // Follow the solved equivalent of each card, keeping the relabeling that
  // turns the solved board into the requested one.
  int row = 0;
  Suits s{0, 1, 2, 3};
  for (size_t d = 0; d < dealt.size(); ++d) {
    int solved = -1;
    for (int suit = 0; suit < 4; ++suit)
      if (s[suit] == dealt[d] % 4)
        solved = dealt[d] / 4 * 4 + suit;
    const Deal *found = nullptr;
    Suits image{0, 1, 2, 3};
    for (const auto &deal : deals[d][row]) {
      if (deal.card == solved)
        found = &deal;
      for (const auto &copy : deal.images)
        if (copy.first == solved) {
          found = &deal;
          image = copy.second;
        }
    }
    if (!found)
      return {}; // the card is already on the board
    Suits combined;
    for (int suit = 0; suit < 4; ++suit)
      combined[suit] = s[image[suit]];
    s = combined;
    row = found->row;
  }
  const Board &b = *rows[f.depth][row];
  const auto &side = b.side[n.player];
  withState(f, n, row, b, [&](auto *, auto *average) {
    withActions(n.actions, [&](auto count) {
      constexpr int A = decltype(count)::value;
      for (size_t h = 0; h < side.hands(); ++h) {
        V w[A];
        const size_t group = h & ~size_t(3), lane = h & 3;
        const float sum = averageWeights<A>(average, side.padded(), group, w)[lane];
        const int target = lookup[n.player][relabel(side.c1[h], s) * 52 + relabel(side.c2[h], s)];
        for (int a = 0; a < A && sum; ++a)
          out[a * full + target] = w[a][lane] / sum;
      }
    });
  });
  return out;
}
void FlatSolver::checkpoint(std::ostream &out) const {
  std::function<void(const Forest &)> save = [&](const Forest &f) {
    saveBuffer(out, f.state, f.bytes);
    for (auto &n : f.next)
      save(*n.forest);
  };
  save(top);
}
void FlatSolver::restore(std::istream &in, int completed) {
  std::function<void(Forest &)> load = [&](Forest &f) {
    loadBuffer(in, f.state, f.bytes);
    for (auto &n : f.next)
      load(*n.forest);
  };
  load(top);
  trained = completed;
}
} // namespace sui
