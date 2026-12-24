#pragma once
#include "json.hpp"
#include "ranges/RiverRangeManager.h"
#include "solver/Engine.h"

namespace sui {
struct SolverSettings {
  bool flat = true;          // FlatSolver, or the recursive reference engine
  bool symmetry = true;      // flat only: solve suit-equivalent cards once
  bool compactRiver = false; // flat only: one-byte averages on future rivers
  int threads = 1;           // below one uses every core
  int iterations = 100;
  int checkInterval = 10; // iterations between exploitability checks
  float accuracy = 0;     // stop at this exploitability, in percent of the pot
  int checkpointEvery = 0;
  std::string checkpointPath, resumePath;
};

// Runs one solve: storage budget, training, live frames, checkpoints, export.
class Solver {
public:
  // Checks the storage budget without allocating training state.
  Solver(GameTreeNode &root, float pot, Ranges ranges, uint64_t board, std::vector<int> deck,
         std::shared_ptr<Dic5Compairer> evaluator, const nlohmann::json &locks, const SolverSettings &settings);
  void train();
  // Exports this many streets. The JSON shape is TexasSolver's.
  nlohmann::json dump(int streets);

private:
  GameTreeNode &root;
  const float pot;
  const Ranges ranges;
  const uint64_t board;
  const std::vector<int> deck;
  const SolverSettings settings;
  RiverRangeManager ranks;
  std::unique_ptr<Engine> engine;
  std::string identity;  // a checkpoint only resumes the same solve
  double dealWeight = 0; // total weight of every compatible pair of hands

  void installLocks(const nlohmann::json &locks);
  float exploitability(int iteration);
  nlohmann::json strategy(const GameTreeNode &node, const std::vector<int> &dealt) const;
  nlohmann::json exportNode(const GameTreeNode &node, std::vector<int> &dealt, size_t streets,
                            const std::map<const GameTreeNode *, nlohmann::json> &values) const;
  std::map<const GameTreeNode *, nlohmann::json> policyValues();
  void saveCheckpoint(int completed) const;
  int restoreCheckpoint();
};
} // namespace sui
