#include "solver/Solver.h"
#include "solver/FlatSolver.h"
#include "solver/RecursiveSolver.h"
#include "tools/CheckpointBuffer.h"
#include <algorithm>
#include <cmath>
#include <cstdio>
#include <cstdlib>
#include <fstream>
#include <iostream>
#include <omp.h>
#include <stdexcept>
#include <unistd.h>

using nlohmann::json;
using std::runtime_error;
using std::string;
using std::vector;

namespace sui {
namespace {
constexpr char checkpointMagic[] = "SUISTATE2";

bool enabled(const char *name) {
  const char *value = std::getenv(name);
  return value && string(value) == "1";
}
json describe(const GameTreeNode &node) {
  json out = {node.type, node.player, node.actions, node.payoff[0], node.payoff[1]};
  for (const auto &child : node.children)
    out.push_back(describe(*child));
  return out;
}
void clearLocks(GameTreeNode &node) {
  node.lockedHands.clear();
  for (auto &child : node.children)
    clearLocks(*child);
}
void checkStorageBudget(double bytes) {
  const double estimate = bytes / 1048576;
  char line[256];
  std::snprintf(line, sizeof(line), "Sui estimated strategy storage: %.1f MiB", estimate);
  std::cout << line << std::endl;
  const char *value = std::getenv("SUI_SOLVER_MEMORY_LIMIT_MB");
  if (!value)
    return;
  const double limit = std::stod(value);
  if (!std::isfinite(limit) || limit < 0)
    throw runtime_error("Invalid strategy storage budget");
  if (limit == 0 || estimate <= limit)
    return;
  // The app reads these two lines to suggest a larger budget.
  std::snprintf(line, sizeof(line), "SUI_MEMORY_REQUIRED_MB: %.17g", estimate);
  std::cerr << line << std::endl;
  std::snprintf(line, sizeof(line),
                "SUI_MEMORY_LIMIT: Estimated strategy RAM %.1f GiB exceeds the %.1f GiB RAM budget. "
                "Reduce future-street sizes or raise depth.",
                estimate / 1024, limit / 1024);
  std::cerr << line << std::endl;
  throw runtime_error(line);
}
} // namespace

Solver::Solver(GameTreeNode &root, float pot, Ranges ranges_, uint64_t board, vector<int> deck_,
               std::shared_ptr<Dic5Compairer> evaluator, const json &locks, const SolverSettings &settings)
    : root(root), pot(pot), ranges(std::move(ranges_)), board(board), deck(std::move(deck_)), settings(settings),
      ranks(std::move(evaluator), board) {
  omp_set_num_threads(settings.threads < 1 ? omp_get_num_procs() : settings.threads);
  for (const auto &a : ranges[0])
    for (const auto &b : ranges[1])
      if (!(a.mask() & b.mask()))
        dealWeight += double(a.weight) * b.weight;
  if (dealWeight == 0)
    throw runtime_error("Starting ranges have no compatible deal with positive weight");
  // Fixed mixes can restrict suit symmetry, so they precede the storage plan.
  installLocks(locks);
  int symmetries = 0;
  if (settings.flat && FlatSolver::supports(root)) {
    auto flat = std::make_unique<FlatSolver>(root, ranges, board, deck, ranks, settings.symmetry, settings.compactRiver);
    symmetries = flat->symmetries();
    std::cout << "SUI_FLAT: suit symmetries " << symmetries << std::endl;
    engine = std::move(flat);
  } else {
    if (settings.flat)
      std::cout << "SUI_FLAT: too many actions at one decision; using the recursive engine" << std::endl;
    engine = std::make_unique<RecursiveSolver>(root, ranges, board, deck, ranks);
  }
  json id = {{"symmetries", symmetries}, {"compactRiver", settings.compactRiver}, {"board", board}, {"deck", deck},
             {"locks", locks}, {"tree", describe(root)}};
  for (int p = 0; p < 2; ++p)
    for (const auto &hand : ranges[p])
      id["ranges"][p].push_back({hand.card1, hand.card2, hand.weight});
  identity = id.dump();
  checkStorageBudget(engine->stateBytes());
}

void Solver::installLocks(const json &locks) {
  clearLocks(root); // a console session may solve the same tree again
  for (const auto &lock : locks) {
    auto *node = &root;
    for (const auto &key : lock.at("path").get<vector<string>>()) {
      const auto it = std::find(node->actions.begin(), node->actions.end(), key);
      if (it == node->actions.end())
        throw runtime_error("Unknown node lock action");
      node = node->children[it - node->actions.begin()].get();
    }
    if (node->type != GameTreeNode::Action)
      throw runtime_error("Node lock requires a decision");
    const auto mix = lock.at("mix").get<vector<double>>();
    if (node->actions != lock.at("actions").get<vector<string>>() || mix.size() != node->actions.size())
      throw runtime_error("Node lock actions do not match the decision");
    double total = 0;
    for (double p : mix) {
      if (!(p >= 0 && p <= 1))
        throw runtime_error("Invalid node lock frequency");
      total += p;
    }
    if (std::abs(total - 1) >= 1e-6)
      throw runtime_error("Node lock frequencies must sum to one");
    const auto combos = lock.at("combos").get<vector<string>>();
    if (combos.empty())
      throw runtime_error("Empty node lock");
    const auto &range = ranges[node->player];
    for (const auto &combo : combos) {
      const auto it = std::find_if(range.begin(), range.end(), [&](const PrivateCards &hand) {
        const string key = hand.toString();
        return key == combo || key.substr(2) + key.substr(0, 2) == combo;
      });
      if (it == range.end() ||
          !node->lockedHands.emplace(it - range.begin(), vector<float>(mix.begin(), mix.end())).second)
        throw runtime_error("Unknown or repeated node lock combo");
    }
  }
}

float Solver::exploitability(int iteration) {
  std::cout << "Iter: " << iteration << std::endl;
  double total = 0;
  for (int player = 0; player < 2; ++player) {
    const auto values = engine->run(Engine::BestResponse, player, 0);
    double value = 0;
    for (size_t h = 0; h < values.size(); ++h)
      value += double(values[h]) * ranges[player][h].weight;
    value /= dealWeight;
    std::cout << "player " << player << " exploitability " << value << std::endl;
    total += value;
  }
  const float percent = total / 2 / pot * 100;
  std::cout << "Total exploitability " << percent << " precent" << std::endl;
  return percent;
}

void Solver::train() {
  engine->allocate();
  int completed = settings.resumePath.empty() ? 0 : restoreCheckpoint(), checked = completed;
  exploitability(0);
  const bool stream = enabled("SUI_SOLVER_PREVIEW_STDOUT");
  const char *stopPath = std::getenv("SUI_SOLVER_STOP_PATH");
  const auto stopped = [&] { return stopPath && access(stopPath, F_OK) == 0; };
  while (completed < settings.iterations) {
    // A stop can arrive during an exploitability check. A new solve needs one
    // complete iteration before it can export a strategy.
    if (completed > 0 && stopped())
      break;
    ++completed;
    for (int player = 0; player < 2; ++player)
      engine->run(Engine::Train, player, completed);
    if (stream) {
      const json frame = {{"node_type", "action_node"}, {"player", root.player},       {"actions", root.actions},
                          {"iteration", completed},     {"strategy", strategy(root, {})}};
      std::cout << "SUI_ITERATION: " << completed << "\nSUI_PREVIEW: " << frame.dump() << std::endl;
    }
    if (settings.checkpointEvery && completed % settings.checkpointEvery == 0)
      saveCheckpoint(completed);
    if (completed > 1 && (completed - 1) % settings.checkInterval == 0) {
      checked = completed;
      if (exploitability(completed) <= settings.accuracy)
        break;
    }
  }
  if (checked != completed && stopped())
    exploitability(completed);
  if (!settings.checkpointPath.empty())
    saveCheckpoint(completed);
}

json Solver::strategy(const GameTreeNode &node, const vector<int> &dealt) const {
  auto mix = engine->average(node, dealt);
  if (mix.empty())
    return nullptr;
  uint64_t runout = 0;
  for (int card : dealt)
    runout |= uint64_t(1) << card;
  const auto &range = ranges[node.player];
  json out = {{"actions", node.actions}, {"strategy", json::object()}};
  for (size_t h = 0; h < range.size(); ++h) {
    if (range[h].mask() & runout)
      continue;
    const auto lock = node.lockedHands.find(h);
    vector<float> row;
    for (size_t a = 0; a < node.actions.size(); ++a)
      row.push_back(lock == node.lockedHands.end() ? mix[a * range.size() + h] : lock->second[a]);
    out["strategy"][range[h].toString()] = row;
  }
  return out;
}

json Solver::exportNode(const GameTreeNode &node, vector<int> &dealt, size_t streets,
                        const std::map<const GameTreeNode *, json> &values) const {
  if (node.type == GameTreeNode::Chance) {
    json cards = json::object();
    if (dealt.size() + 1 < streets)
      for (int card : deck) {
        dealt.push_back(card);
        auto child = exportNode(*node.children[0], dealt, streets, values);
        dealt.pop_back();
        if (!child.is_null())
          cards[cardName(card)] = std::move(child);
      }
    json out = {{"node_type", "chance_node"}, {"deal_number", cards.size()}};
    if (!cards.empty())
      out["dealcards"] = std::move(cards);
    return out;
  }
  if (node.type != GameTreeNode::Action)
    return nullptr;
  json out = {{"node_type", "action_node"}, {"player", node.player}, {"actions", node.actions}};
  for (size_t a = 0; a < node.actions.size(); ++a) {
    auto child = exportNode(*node.children[a], dealt, streets, values);
    if (!child.is_null())
      out["childrens"][node.actions[a]] = std::move(child);
  }
  auto mix = strategy(node, dealt);
  if (!mix.is_null())
    out["strategy"] = std::move(mix);
  if (dealt.empty() && values.count(&node))
    out.update(values.at(&node));
  return out;
}

// Both players' values under the exported strategies, per unit of the opposing
// weight each hand faces, at every first-street decision.
std::map<const GameTreeNode *, json> Solver::policyValues() {
  std::map<const GameTreeNode *, json> result;
  for (int player = 0; player < 2; ++player) {
    const Engine::Visit visit = [&](const GameTreeNode &node, const vector<float> &value, const vector<float> &reach) {
      json ev = json::object(), masses = json::object();
      for (size_t h = 0; h < value.size(); ++h) {
        const auto &hand = ranges[player][h];
        double mass = 0;
        for (size_t j = 0; j < reach.size(); ++j)
          if (!(ranges[1 - player][j].mask() & hand.mask()))
            mass += reach[j];
        if (mass > 0) {
          ev[hand.toString()] = value[h] / mass;
          masses[hand.toString()] = mass;
        }
      }
      result[&node] = {{"ev", std::move(ev)}, {"ev_mass", std::move(masses)}};
    };
    engine->run(Engine::Policy, player, 0, &visit);
  }
  return result;
}

json Solver::dump(int streets) {
  vector<int> dealt;
  return exportNode(root, dealt, streets, enabled("SUI_SOLVER_EXPORT_EV") ? policyValues() : decltype(policyValues()){});
}

void Solver::saveCheckpoint(int completed) const {
  const string temporary = settings.checkpointPath + ".tmp";
  {
    std::ofstream out(temporary, std::ios::binary | std::ios::trunc);
    const uint64_t size = identity.size();
    out.write(checkpointMagic, sizeof(checkpointMagic));
    saveBuffer(out, &completed, 1);
    saveBuffer(out, &size, 1);
    saveBuffer(out, identity.data(), size);
    engine->checkpoint(out);
    out.close();
    if (!out)
      throw runtime_error("Checkpoint write failed");
  }
  if (std::rename(temporary.c_str(), settings.checkpointPath.c_str()))
    throw runtime_error("Cannot replace checkpoint");
  std::cout << "SUI_CHECKPOINT: completed=" << completed << std::endl;
}

int Solver::restoreCheckpoint() {
  std::ifstream in(settings.resumePath, std::ios::binary);
  char magic[sizeof(checkpointMagic)] = {};
  in.read(magic, sizeof(magic));
  if (!in || string(magic) != checkpointMagic)
    throw runtime_error("Not a checkpoint from this solver version");
  int completed = 0;
  uint64_t size = 0;
  loadBuffer(in, &completed, 1);
  loadBuffer(in, &size, 1);
  string saved(size == identity.size() ? size : 0, '\0');
  if (!saved.empty())
    loadBuffer(in, saved.data(), size);
  if (saved != identity)
    throw runtime_error("Checkpoint tree, ranges or engine mismatch");
  engine->restore(in, completed);
  if (in.peek() != std::char_traits<char>::eof())
    throw runtime_error("Trailing checkpoint data");
  std::cout << "SUI_RESUMED: completed=" << completed << std::endl;
  return completed;
}
} // namespace sui
