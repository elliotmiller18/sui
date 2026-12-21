#include "trainable/PackedTrainable.h"
#include "nodes/ActionNode.h"
#include "tools/SuiOptions.h"
#include <cmath>
#include <cstring>
#include <limits>
#include <type_traits>
DealLayout::DealLayout(const vector<PrivateCards> &range,
                       const vector<Card> &deck, uint64_t board, int gap,
                       bool blocked, const int (*symmetry)[4]) {
  const int n = deck.size();
  fullHands = range.size();
  rowForDeal.assign(gap == 2 ? n * n + n + 1 : gap == 1 ? n + 1 : 1, -1);
  handOffsets.push_back(0);
  auto add = [&](int deal, uint64_t mask) {
    rowForDeal.at(deal) = rows++;
    if (blocked) {
      hands.emplace_back();
      for (size_t h = 0; h < range.size(); ++h)
        if (!(range[h].toBoardLong() & mask))
          hands.back().push_back(h);
      totalHands += hands.back().size();
    } else
      totalHands += range.size();
    handOffsets.push_back(totalHands);
  };
  if (!gap)
    add(0, board);
  for (int a = 0; gap && a < n; ++a) {
    auto first = uint64_t(1) << const_cast<Card &>(deck[a]).getCardInt();
    if (first & board)
      continue;
    if (symmetry &&
        symmetry[0][const_cast<Card &>(deck[a]).getCardInt() % 4] < 0)
      continue;
    if (gap == 1)
      add(a + 1, board | first);
    else
      for (int b = 0; b < n; ++b) {
        auto second = uint64_t(1) << const_cast<Card &>(deck[b]).getCardInt();
        if (second & (board | first))
          continue;
        if (symmetry &&
            symmetry[a + 1][const_cast<Card &>(deck[b]).getCardInt() % 4] < 0)
          continue;
        add(1 + n + n * a + b, board | first | second);
      }
  }
}
namespace {
uint16_t encode(float f) {
  if (!std::isfinite(f))
    throw runtime_error("Non-finite packed strategy state");
  uint32_t bits;
  memcpy(&bits, &f, 4);
  bits += 0x7fff + ((bits >> 16) & 1);
  return uint16_t(bits >> 16);
}
float decode(uint16_t value) {
  uint32_t bits = uint32_t(value) << 16;
  float f;
  memcpy(&f, &bits, 4);
  return f;
}
} // namespace
PackedStore::PackedStore(ActionNode &n, vector<PrivateCards> &r,
                         shared_ptr<DealLayout> l, bool compact)
    : compactRiver(compact), node(n), range(r), layout(std::move(l)),
      actions(n.getActions().size()), views(layout->rows),
      initialized(views.size(), 0) {
  const auto count = layout->totalHands * actions;
  if (sui::options.halfRegret)
    regrets16.resize(count);
  else
    regrets.resize(count);
  if (compactRiver)
    averageCDF.resize(layout->totalHands * (actions - 1));
  else if (sui::options.halfAverage)
    average16.resize(count);
  else
    average.resize(count);
  for (int i = 0; i < views.size(); ++i) {
    views[i].store = this;
    views[i].row = i;
  }
}
PackedTrainable *PackedStore::get(int deal, bool create) {
  if (deal < 0 || deal >= layout->rowForDeal.size())
    throw runtime_error("Packed deal out of bounds");
  int row = layout->rowForDeal[deal];
  if (row < 0)
    return nullptr;
  if (create && !initialized[row])
    initialized[row] = 1;
  return initialized[row] ? &views[row] : nullptr;
}
float PackedStore::read(bool avg, size_t i) const {
  return avg ? (sui::options.halfAverage ? decode(average16[i]) : average[i])
             : (sui::options.halfRegret ? decode(regrets16[i]) : regrets[i]);
}
void PackedStore::write(bool avg, size_t i, float value) {
  if (avg) {
    if (sui::options.halfAverage)
      average16[i] = encode(value);
    else
      average[i] = value;
  } else {
    if (sui::options.halfRegret)
      regrets16[i] = encode(value);
    else
      regrets[i] = value;
  }
}
namespace {
// Written for Sui. Specialize common betting nodes once per row, keeping
// action columns in registers. Never reassociate an individual hand's sums.
// The generic loops below still handle large menus and rounded regrets.
#if defined(__aarch64__) && defined(__clang__)
// ARM64 has no gather/scatter. Move four lanes through the deal layout at
// the boundary. The persistent regret and average columns are contiguous.
using Four = float __attribute__((ext_vector_type(4)));
using Two = float __attribute__((ext_vector_type(2)));
using Wide = double __attribute__((ext_vector_type(2)));
inline Four readFour(const float *p) {
  Four value;
  memcpy(&value, p, sizeof(value));
  return value;
}
inline void writeFour(float *p, Four value) {
  memcpy(p, &value, sizeof(value));
}
inline Four gather(const float *p, const uint16_t *indices) {
  return {p[indices[0]], p[indices[1]], p[indices[2]], p[indices[3]]};
}
inline void scatter(float *p, const uint16_t *indices, Four value) {
  for (int lane = 0; lane < 4; ++lane)
    p[indices[lane]] = value[lane];
}
inline Four discounted(Four v, double alpha) {
  // Positive regrets use the original double discount before rounding.
  Two lo =
      __builtin_convertvector(__builtin_convertvector(v.lo, Wide) * alpha, Two);
  Two hi =
      __builtin_convertvector(__builtin_convertvector(v.hi, Wide) * alpha, Two);
  Four positive = {lo[0], lo[1], hi[0], hi[1]};
  return v > 0.f ? positive : v * 0.5f;
}
inline Four normalized(Four v, Four sum, float uniform) {
  // Use a benign denominator even for hands with no positive regret.
  return sum == 0.f ? Four(uniform) : v / (sum == 0.f ? Four(1.f) : sum);
}
template <int A>
void updateFour(float *regret, float *average, const vector<float> *children,
                float *payoff, size_t count, const uint16_t *hands,
                double alpha, float coefficient) {
  const float uniform = 1.0 / A;
  for (size_t h = 0; h + 4 <= count; h += 4) {
    Four r[A], action[A], weight[A], sum = {}, expected = {};
    for (int a = 0; a < A; ++a) {
      r[a] = readFour(regret + a * count + h);
      action[a] = gather(children[a].data(), hands + h);
      weight[a] = r[a] > 0.f ? r[a] : Four(0.f);
      sum += weight[a];
    }
    for (int a = 0; a < A; ++a)
      expected += normalized(weight[a], sum, uniform) * action[a];
    scatter(payoff, hands + h, expected);
    sum = Four(0.f);
    for (int a = 0; a < A; ++a) {
      r[a] = discounted((action[a] - expected) + r[a], alpha);
      writeFour(regret + a * count + h, r[a]);
      weight[a] = r[a] > 0.f ? r[a] : Four(0.f);
      sum += weight[a];
    }
    if (!average)
      continue;
    for (int a = 0; a < A; ++a) {
      float *target = average + a * count + h;
      Four value = readFour(target) * 0.9f;
      value += normalized(weight[a], sum, uniform) * coefficient;
      writeFour(target, value);
    }
  }
}
#endif

template <int A, bool Average, typename T>
void probabilities(const T *__restrict state, size_t count,
                   const uint16_t *hands, float *__restrict result,
                   size_t stride) {
  const float uniform = 1.0 / A;
  size_t start = 0;
#if defined(__aarch64__) && defined(__clang__)
  if constexpr (std::is_same_v<T, float>) {
    if (sui::options.simd && hands) {
      for (; start + 4 <= count; start += 4) {
        Four weight[A], sum = {};
        for (int a = 0; a < A; ++a) {
          Four v = readFour(state + a * count + start);
          weight[a] = Average ? v : (v > 0.f ? v : Four(0.f));
          sum += weight[a];
        }
        for (int a = 0; a < A; ++a)
          scatter(result + a * stride, hands + start,
                  normalized(weight[a], sum, uniform));
      }
    }
  }
#endif
  for (size_t h = start; h < count; ++h) {
    float weight[A], sum = 0;
    for (int a = 0; a < A; ++a) {
      const auto x = state[a * count + h];
      float v;
      if constexpr (std::is_same_v<T, uint16_t>)
        v = decode(x);
      else
        v = x;
      weight[a] = Average ? v : max(0.f, v);
      sum += weight[a];
    }
    const auto dest = hands ? hands[h] : h;
    for (int a = 0; a < A; ++a)
      result[a * stride + dest] = sum ? weight[a] / sum : uniform;
  }
}

template <int A, bool Fused, typename T>
void discount(float *__restrict regret, T *__restrict average,
              const float *__restrict values, const vector<float> *children,
              float *__restrict payoff, size_t count, const uint16_t *hands,
              size_t stride, double alpha, float coefficient) {
  const float uniform = 1.0 / A;
  size_t start = 0;
#if defined(__aarch64__) && defined(__clang__)
  if constexpr (Fused && std::is_same_v<T, float>) {
    if (sui::options.simd && hands && count >= 4) {
      updateFour<A>(regret, average, children, payoff, count, hands, alpha,
                    coefficient);
      start = count - count % 4;
    }
  }
#endif
  for (size_t h = start; h < count; ++h) {
    const auto src = hands ? hands[h] : h;
    float delta[A];
    if constexpr (Fused) {
      // The updating player's reach is unchanged in all child calls.
      // Delay regret matching until child returns are available, so we
      // need neither an action-by-hand strategy nor a regret matrix.
      float positive[A], total = 0, expected = 0;
      for (int a = 0; a < A; ++a) {
        positive[a] = max(0.f, regret[a * count + h]);
        total += positive[a];
      }
      for (int a = 0; a < A; ++a) {
        const float p = total ? positive[a] / total : uniform;
        expected += p * children[a][src];
      }
      payoff[src] = expected;
      for (int a = 0; a < A; ++a)
        delta[a] = children[a][src] - expected;
    } else {
      for (int a = 0; a < A; ++a)
        delta[a] = values[a * stride + src];
    }
    float weight[A], sum = 0;
    for (int a = 0; a < A; ++a) {
      auto &r = regret[a * count + h];
      float v = delta[a] + r;
      r = v > 0 ? float(v * alpha) : v * 0.5f;
      weight[a] = max(0.f, r);
      sum += weight[a];
    }
    if (!average)
      continue;
    for (int a = 0; a < A; ++a) {
      auto &x = average[a * count + h];
      float c;
      if constexpr (std::is_same_v<T, uint16_t>)
        c = decode(x);
      else
        c = x;
      c *= 0.9f;
      const float p = sum ? weight[a] / sum : uniform;
      c += p * coefficient;
      if constexpr (std::is_same_v<T, uint16_t>)
        x = encode(c);
      else
        x = c;
    }
  }
}

template <typename F> bool commonActions(int actions, F apply) {
  switch (actions) {
  case 2:
    apply(std::integral_constant<int, 2>{});
    break;
  case 3:
    apply(std::integral_constant<int, 3>{});
    break;
  case 4:
    apply(std::integral_constant<int, 4>{});
    break;
  default:
    return false;
  }
  return true;
}
} // namespace

const vector<float> PackedTrainable::getAverageStrategy() {
  return strategy(true);
}
const vector<float> PackedTrainable::getcurrentStrategy() {
  return strategy(false);
}
vector<float> PackedTrainable::strategy(bool avg) const {
  auto &s = *store;
  auto &l = *s.layout;
  const auto count = l.handCount(row), base = l.handOffsets[row] * s.actions;
  vector<float> result(s.actions * l.fullHands, 1.0 / s.actions);
  if (!count)
    return result;
  const auto *hands = l.hands.empty() ? nullptr : l.hands[row].data();
  if (avg && s.compactRiver) {
    // The final CDF boundary is always one. Decode only at a check or export.
    if (s.initialized[row] != 2)
      return result;
    const auto start = l.handOffsets[row] * (s.actions - 1);
    for (size_t h = 0; h < count; ++h) {
      int prev = 0;
      for (int a = 0; a < s.actions; ++a) {
        int next =
            a + 1 == s.actions ? 255 : s.averageCDF[start + a * count + h];
        result[a * l.fullHands + l.hand(row, h)] = (next - prev) / 255.f;
        prev = next;
      }
    }
    return result;
  }
  if (sui::options.kernels && !sui::options.halfRegret &&
      commonActions(s.actions, [&](auto actions) {
        constexpr int A = decltype(actions)::value;
        if (!avg)
          probabilities<A, false>(s.regrets.data() + base, count, hands,
                                  result.data(), l.fullHands);
        else if (sui::options.halfAverage)
          probabilities<A, true>(s.average16.data() + base, count, hands,
                                 result.data(), l.fullHands);
        else
          probabilities<A, true>(s.average.data() + base, count, hands,
                                 result.data(), l.fullHands);
      }))
    return result;

  auto weight = [&](size_t index) {
    return avg ? s.read(true, index) : max(0.0f, s.read(false, index));
  };
  for (size_t h = 0; h < count; ++h) {
    float sum = 0;
    for (int a = 0; a < s.actions; ++a)
      sum += weight(base + a * count + h);
    for (int a = 0; a < s.actions; ++a)
      result[a * l.fullHands + l.hand(row, h)] =
          sum ? weight(base + a * count + h) / sum : 1.0 / s.actions;
  }
  return result;
}
namespace {
std::pair<double, float> coefficients(int iteration) {
  double alpha;
  float coefficient;
  if (sui::options.coefficients) {
    thread_local int previous = -1;
    thread_local double cachedAlpha;
    thread_local float cachedCoefficient;
    if (previous != iteration) {
      auto a = pow(iteration, 1.5f);
      cachedAlpha = a / (1 + a);
      cachedCoefficient = pow(float(iteration) / (iteration + 1), 2.0f);
      previous = iteration;
    }
    alpha = cachedAlpha;
    coefficient = cachedCoefficient;
  } else {
    auto a = pow(iteration, 1.5f);
    alpha = a / (1 + a);
    coefficient = pow(float(iteration) / (iteration + 1), 2.0f);
  }
  return {alpha, coefficient};
}
// Each action distribution has mass one. Consequently all rows have
// the same running weight after n updates, even when reach is zero.
// Recompute that scalar once per iteration per worker, including on resume.
float riverStep(int iteration) {
  thread_local int last = 0;
  thread_local double mass = 0;
  thread_local float step = 0;
  if (last > iteration) {
    last = 0;
    mass = 0;
  }
  while (last < iteration) {
    ++last;
    const auto weight = coefficients(last).second;
    mass = 0.9f * mass + weight;
    step = float(weight / mass);
  }
  return step;
}
} // namespace

void PackedTrainable::updateRiver(int iteration) {
  auto &s = *store;
  const auto start = s.layout->handOffsets[row];
  const auto count = s.layout->handCount(row);
  const auto *regret = s.regrets.data() + start * s.actions;
  const float step = riverStep(iteration);
  // A common stochastic rounding offset for all thresholds of a hand
  // preserves order. Vary it by hand, deal and iteration to avoid sticking
  // near pure strategies. No mutable RNG or dependence on worker order.
  const uint32_t seed =
      uint32_t(iteration) * 0x9e3779b9u + uint32_t(row) * 0x85ebca6bu;
  size_t h = 0;
#if defined(__aarch64__) && defined(__clang__)
  if (sui::options.simd) {
    using UInt4 = uint32_t __attribute__((ext_vector_type(4)));
    using Byte4 = uint8_t __attribute__((ext_vector_type(4)));
    commonActions(s.actions, [&](auto actions) {
      constexpr int A = decltype(actions)::value;
      auto *cdf = s.averageCDF.data() + start * (A - 1);
      const UInt4 lane = {0, 1, 2, 3};
      for (; h + 4 <= count; h += 4) {
        UInt4 bits = seed + (lane + uint32_t(h)) * 0xc2b2ae35u;
        bits = (bits ^ (bits >> 16)) * 0x7feb352du;
        Four dither = __builtin_convertvector(bits >> 16, Four) * (1.f / 65536);
        Four weight[A], total = {}, prefix = {};
        for (int a = 0; a < A; ++a) {
          Four r = readFour(regret + a * count + h);
          weight[a] = r > 0.f ? r : Four(0.f);
          total += weight[a];
        }
        for (int a = 0; a + 1 < A; ++a) {
          auto *target = cdf + a * count + h;
          Byte4 old;
          memcpy(&old, target, sizeof(old));
          prefix += weight[a];
          Four p = normalized(prefix, total, float(a + 1) / A);
          Four value = (1.f - step) * __builtin_convertvector(old, Four) +
                       (255.f * step) * p + dither;
          Byte4 q = __builtin_convertvector(value > 255.f ? Four(255.f) : value,
                                            Byte4);
          memcpy(target, &q, sizeof(q));
        }
      }
    });
  }
#endif
  for (; h < count; ++h) {
    uint32_t bits = seed + uint32_t(h) * 0xc2b2ae35u;
    bits = (bits ^ (bits >> 16)) * 0x7feb352du;
    const float dither = float(bits >> 16) * (1.f / 65536);
    float total = 0, prefix = 0;
    for (int a = 0; a < s.actions; ++a)
      total += max(0.f, regret[a * count + h]);
    for (int a = 0; a + 1 < s.actions; ++a) {
      auto &q = s.averageCDF[start * (s.actions - 1) + a * count + h];
      prefix += max(0.f, regret[a * count + h]);
      const float p = total ? prefix / total : float(a + 1) / s.actions;
      q = uint8_t(min(255.f, (1.f - step) * q + (255.f * step) * p + dither));
    }
  }
  s.initialized[row] = 2;
}

void PackedTrainable::updateFromChildren(const vector<vector<float>> &children,
                                         vector<float> &payoff, int iteration) {
  auto &s = *store;
  auto &l = *s.layout;
  const auto count = l.handCount(row), base = l.handOffsets[row] * s.actions;
  if (!count)
    return;
  const auto *hands = l.hands.empty() ? nullptr : l.hands[row].data();
  const auto coef = coefficients(iteration);
  if (!commonActions(s.actions, [&](auto actions) {
        constexpr int A = decltype(actions)::value;
        auto update = [&](auto *average) {
          discount<A, true>(s.regrets.data() + base,
                            average ? average + base : nullptr, nullptr,
                            children.data(), payoff.data(), count, hands,
                            l.fullHands, coef.first, coef.second);
        };
        if (sui::options.halfAverage)
          update(s.average16.data());
        else
          update(s.compactRiver ? nullptr : s.average.data());
      }))
    throw runtime_error("Unsupported fused action count");
  if (s.compactRiver)
    updateRiver(iteration);
}

void PackedTrainable::updateRegrets(const vector<float> &values, int iteration,
                                    const vector<float> &) {
  auto &s = *store;
  auto &l = *s.layout;
  const auto count = l.handCount(row), base = l.handOffsets[row] * s.actions;
  const auto coef = coefficients(iteration);
  const double alpha = coef.first;
  const float coefficient = coef.second;
  if (!count)
    return;
  const auto *hands = l.hands.empty() ? nullptr : l.hands[row].data();
  if (sui::options.kernels && !sui::options.halfRegret &&
      commonActions(s.actions, [&](auto actions) {
        constexpr int A = decltype(actions)::value;
        auto update = [&](auto *average) {
          discount<A, false>(s.regrets.data() + base,
                             average ? average + base : nullptr, values.data(),
                             nullptr, nullptr, count, hands, l.fullHands, alpha,
                             coefficient);
        };
        if (sui::options.halfAverage)
          update(s.average16.data());
        else
          update(s.compactRiver ? nullptr : s.average.data());
      })) {
    if (s.compactRiver)
      updateRiver(iteration);
    return;
  }
  for (size_t h = 0; h < count; ++h) {
    float sum = 0;
    for (int a = 0; a < s.actions; ++a) {
      auto index = base + a * count + h;
      float v = values[a * l.fullHands + l.hand(row, h)] + s.read(false, index);
      if (v > 0)
        v *= alpha;
      else
        v *= 0.5f;
      s.write(false, index, v);
      sum += max(0.0f, s.read(false, index));
    }
    if (s.compactRiver)
      continue;
    for (int a = 0; a < s.actions; ++a) {
      auto index = base + a * count + h;
      float c = s.read(true, index);
      c *= 0.9f;
      const float p =
          sum ? max(0.0f, s.read(false, index)) / sum : 1.0 / s.actions;
      c += p * coefficient;
      s.write(true, index, c);
    }
  }
  if (s.compactRiver)
    updateRiver(iteration);
}
void PackedTrainable::copyStrategy(shared_ptr<Trainable> other) {
  auto from = dynamic_pointer_cast<PackedTrainable>(other);
  if (!from)
    throw runtime_error("Mismatched trainable representation");
  auto &s = *store;
  auto &t = *from->store;
  auto &l = *s.layout;
  const auto count = l.handCount(row), base = l.handOffsets[row] * s.actions;
  // Warmup copies rank-equivalent deals. Map by original hand, never compact
  // index.
  auto &fl = *t.layout;
  auto fc = fl.handCount(from->row), fb = fl.handOffsets[from->row] * t.actions;
  vector<int> source(l.fullHands, -1);
  for (size_t h = 0; h < fc; ++h)
    source[fl.hand(from->row, h)] = h;
  for (size_t h = 0; h < count; ++h)
    for (int a = 0; a < s.actions; ++a) {
      int sh = source[l.hand(row, h)];
      for (bool avg : {false, true})
        s.write(avg, base + a * count + h,
                sh < 0 ? 0 : t.read(avg, fb + a * fc + sh));
    }
}
json PackedTrainable::dump_strategy(bool withState) {
  if (withState)
    throw runtime_error(
        "Use a solver checkpoint, not strategy export, for state");
  auto &s = *store;
  auto probabilities = getAverageStrategy();
  json result;
  vector<string> actions;
  for (auto &a : s.node.getActions())
    actions.push_back(a.toString());
  result["actions"] = actions;
  for (int h = 0; h < s.range.size(); ++h) {
    vector<float> hand(s.actions);
    for (int a = 0; a < s.actions; ++a)
      hand[a] = probabilities[a * s.range.size() + h];
    result["strategy"][s.range[h].toString()] = hand;
  }
  return result;
}
namespace {
uint64_t checksum(const void *data, size_t bytes) {
  const auto *p = static_cast<const unsigned char *>(data);
  uint64_t h = 14695981039346656037ULL;
  for (size_t i = 0; i < bytes; ++i) {
    h ^= p[i];
    h *= 1099511628211ULL;
  }
  return h;
}
template <class T>
void saveBuffer(std::ostream &out, const T *data, size_t count) {
  uint64_t bytes = count * sizeof(T), hash = checksum(data, bytes);
  out.write(reinterpret_cast<char *>(&bytes), 8);
  out.write(reinterpret_cast<char *>(&hash), 8);
  out.write(reinterpret_cast<const char *>(data), bytes);
  if (!out)
    throw runtime_error("Checkpoint write failed");
}
template <class T> void loadBuffer(std::istream &in, T *data, size_t count) {
  uint64_t bytes = 0, hash = 0;
  in.read(reinterpret_cast<char *>(&bytes), 8);
  in.read(reinterpret_cast<char *>(&hash), 8);
  if (bytes != count * sizeof(T))
    throw runtime_error("Checkpoint buffer shape mismatch");
  in.read(reinterpret_cast<char *>(data), bytes);
  if (!in || checksum(data, bytes) != hash)
    throw runtime_error("Corrupt checkpoint payload");
}
} // namespace
void PackedStore::checkpoint(std::ostream &out) const {
  saveBuffer(out, regrets.data(), regrets.size());
  saveBuffer(out, average.data(), average.size());
  saveBuffer(out, regrets16.data(), regrets16.size());
  saveBuffer(out, average16.data(), average16.size());
  if (compactRiver)
    saveBuffer(out, averageCDF.data(), averageCDF.size());
  saveBuffer(out, initialized.data(), initialized.size());
}
void PackedStore::restore(std::istream &in) {
  loadBuffer(in, regrets.data(), regrets.size());
  loadBuffer(in, average.data(), average.size());
  loadBuffer(in, regrets16.data(), regrets16.size());
  loadBuffer(in, average16.data(), average16.size());
  if (compactRiver)
    loadBuffer(in, averageCDF.data(), averageCDF.size());
  loadBuffer(in, initialized.data(), initialized.size());
  for (auto v : initialized)
    if (v > (compactRiver ? 2 : 1))
      throw runtime_error("Invalid checkpoint state flag");
  if (compactRiver) {
    for (size_t r = 0; r < layout->rows; ++r) {
      const size_t n = layout->handCount(r);
      const size_t start = layout->handOffsets[r] * (actions - 1);
      for (size_t i = n; i < n * (actions - 1); ++i)
        if (averageCDF[start + i] < averageCDF[start + i - n])
          throw runtime_error("Invalid checkpoint river CDF");
    }
  }
  if (!regrets.size() && !regrets16.size())
    return;
  for (size_t i = 0; i < layout->totalHands * actions; ++i)
    if (!std::isfinite(read(false, i)) ||
        (!compactRiver && !std::isfinite(read(true, i))))
      throw runtime_error("Non-finite checkpoint state");
}
