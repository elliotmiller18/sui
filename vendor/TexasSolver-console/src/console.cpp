// Command-line front end: options, then one command per line from a file or stdin.
#include "Card.h"
#include "GameTree.h"
#include "compairer/Dic5Compairer.h"
#include "solver/Solver.h"
#include <cerrno>
#include <csignal>
#include <cstdlib>
#include <fstream>
#include <iomanip>
#include <iostream>
#include <map>
#include <thread>
#include <unistd.h>

using nlohmann::json;
using namespace std;

namespace {
const char *usage = R"(console_solver -i INPUT -r RESOURCES [-m holdem|shortdeck]
  --optimizations flat|recursive[,compact-river][,no-symmetry]
  --checkpoint FILE [--checkpoint-every N] --resume FILE
  --plan-storage 1 (estimate the first solve without training)
  --validate-evaluator holdem|shortdeck
Without -i, commands are read from standard input.
)";

// The app holds the write end of stdin's pipe. The kernel closes it however the
// app dies, which stops this process even during allocation or export.
void watchParent() {
  const char *guard = getenv("SUI_SOLVER_PARENT_PIPE");
  if (!guard || string(guard) != "1")
    return;
  const char *value = getenv("SUI_SOLVER_PARENT_PID");
  char *end = nullptr;
  const long parent = value ? strtol(value, &end, 10) : 0;
  if (parent <= 1 || !end || *end || getppid() != parent)
    throw runtime_error("GUI parent exited before solver startup");
  // The preview reader disappears at the same moment. Let the watcher report
  // the exit instead of dying on a preview write.
  signal(SIGPIPE, SIG_IGN);
  cout << "SUI_PARENT_GUARD: " << getpid() << " parent " << parent << endl;
  thread([] {
    char byte;
    for (;;) {
      const ssize_t count = ::read(STDIN_FILENO, &byte, 1);
      if (count > 0 || (count < 0 && errno == EINTR))
        continue;
      const char message[] = "SUI_PARENT_EXIT: GUI lifetime pipe closed; stopping solver.\n";
      ::write(STDERR_FILENO, message, sizeof(message) - 1);
      // Do not wait for OpenMP, destructors or allocator locks to unwind.
      ::_exit(125);
    }
  }).detach();
}

int positive(const string &text, const char *name) {
  size_t used = 0;
  const int value = stoi(text, &used);
  if (used != text.size() || value < 1)
    throw runtime_error(string("Invalid ") + name);
  return value;
}

void selectEngine(sui::SolverSettings &settings, const string &specification) {
  bool symmetryNamed = false;
  for (const auto &token : split(specification, ',')) {
    if (token == "flat" || token == "recursive")
      settings.flat = token == "flat";
    else if (token == "compact-river" || token == "no-compact-river")
      settings.compactRiver = token == "compact-river";
    else if (token == "symmetry" || token == "no-symmetry")
      symmetryNamed = settings.symmetry = token == "symmetry";
    else
      throw runtime_error("Unknown solver option: " + token);
  }
  if (!settings.flat && (settings.compactRiver || symmetryNamed))
    throw runtime_error("compact-river and symmetry require the flat engine");
}

// One street's decisions, for the app's node-lock picker.
json describeStreet(const GameTreeNode &node) {
  if (node.type != GameTreeNode::Action)
    return nullptr;
  json children = json::object();
  for (size_t a = 0; a < node.actions.size(); ++a) {
    auto child = describeStreet(*node.children[a]);
    if (!child.is_null())
      children[node.actions[a]] = std::move(child);
  }
  return {{"player", node.player}, {"actions", node.actions}, {"children", children}};
}

class Session {
public:
  Session(string mode, string resources, sui::SolverSettings settings, bool planOnly)
      : mode(std::move(mode)), resources(std::move(resources)), settings(std::move(settings)), planOnly(planOnly) {}

  void read(istream &input) {
    for (string line; !finished && getline(input, line);)
      if (!line.empty())
        execute(line);
  }

private:
  const string mode, resources;
  sui::SolverSettings settings;
  const bool planOnly;
  bool finished = false;
  TreeSettings tree;
  vector<string> board;
  string range[2];
  json locks = json::array();
  int streets = 1;
  unique_ptr<GameTreeNode> root;
  shared_ptr<Dic5Compairer> evaluator;
  unique_ptr<sui::Solver> solver;

  void execute(const string &line) {
    const auto space = line.find(' ');
    const string command = line.substr(0, space), value = space == string::npos ? "" : line.substr(space + 1);
    if (command == "set_pot")
      tree.commit = stof(value) / 2;
    else if (command == "set_effective_stack")
      tree.stack = stof(value) + tree.commit;
    else if (command == "set_board") {
      board = split(value, ',');
      if (board.size() < 3 || board.size() > 5)
        throw runtime_error("Board must have 3 to 5 cards: " + value);
      tree.round = board.size() - 2;
    } else if (command == "set_range_ip")
      range[0] = value;
    else if (command == "set_range_oop")
      range[1] = value;
    else if (command == "set_bet_sizes")
      setSizes(split(value, ','));
    else if (command == "set_allin_threshold")
      tree.allinThreshold = stof(value);
    else if (command == "set_raise_limit") {
      tree.raiseLimit = stoi(value);
      if (tree.raiseLimit < 0 || tree.raiseLimit > 4)
        throw runtime_error("raise limit must be between 0 and 4");
    } else if (command == "set_node_locks") {
      locks = json::parse(value);
      if (!locks.is_array())
        throw runtime_error("Expected an array of node locks");
    } else if (command == "build_tree")
      root = buildTree(tree, false);
    else if (command == "describe_street") {
      ofstream output(value);
      output << describeStreet(*buildTree(tree, true));
      if (!output)
        throw runtime_error("Could not write street tree");
    } else if (command == "set_thread_num")
      settings.threads = stoi(value);
    else if (command == "set_accuracy")
      settings.accuracy = stof(value);
    else if (command == "set_max_iteration")
      settings.iterations = stoi(value);
    else if (command == "set_print_interval")
      settings.checkInterval = positive(value, "print interval");
    else if (command == "set_use_isomorphism") {
      // Accepted for TexasSolver scripts. Suit symmetry is detected instead.
    } else if (command == "start_solve")
      solve();
    else if (command == "set_dump_rounds")
      streets = stoi(value);
    else if (command == "dump_result") {
      if (!solver)
        throw runtime_error("Solve before dumping a result");
      ofstream output(value);
      output << solver->dump(streets);
      output.close();
      if (!output)
        throw runtime_error("Could not write result");
    } else
      cout << "command not recognized: " << command << endl;
  }

  // PLAYER,STREET,bet|raise|donk,PERCENT... or PLAYER,STREET,allin
  void setSizes(const vector<string> &fields) {
    const map<string, int> players{{"ip", 0}, {"oop", 1}}, rounds{{"flop", 1}, {"turn", 2}, {"river", 3}};
    if (fields.size() < 3 || !players.count(fields[0]) || !rounds.count(fields[1]))
      throw runtime_error("Invalid bet sizes");
    auto &sizes = tree.sizes[players.at(fields[0])][rounds.at(fields[1])];
    if (fields[2] == "allin") {
      sizes.allin = true;
      return;
    }
    auto *menu = fields[2] == "bet" ? &sizes.bet : fields[2] == "raise" ? &sizes.raise : &sizes.donk;
    if (menu == &sizes.donk && fields[2] != "donk")
      throw runtime_error("Unknown bet type: " + fields[2]);
    menu->clear();
    for (size_t i = 3; i < fields.size(); ++i)
      menu->push_back(stof(fields[i]));
  }

  void solve() {
    if (!root)
      throw runtime_error("Build a full tree before solving");
    uint64_t mask = 0;
    for (const auto &card : board)
      mask |= uint64_t(1) << parseCard(card);
    if (__builtin_popcountll(mask) != tree.round + 2)
      throw runtime_error("Board has a repeated card");
    if (!evaluator)
      evaluator = make_shared<Dic5Compairer>(resources, mode);
    vector<int> deck;
    for (int card = mode == "shortdeck" ? parseCard("6c") : 0; card < 52; ++card)
      deck.push_back(card);
    solver = make_unique<sui::Solver>(*root, tree.commit * 2, sui::Ranges{parseRange(range[0], mask), parseRange(range[1], mask)},
                                      mask, deck, evaluator, locks, settings);
    if (planOnly)
      finished = true;
    else
      solver->train();
  }
};

void run(int argc, const char **argv) {
  map<string, string> options{{"-i", ""}, {"-r", "./resources"}, {"-m", "holdem"}, {"--optimizations", ""},
                              {"--checkpoint", ""}, {"--checkpoint-every", ""}, {"--resume", ""},
                              {"--plan-storage", ""}, {"--validate-evaluator", ""}};
  for (int i = 1; i < argc; i += 2) {
    if (string(argv[i]) == "--help") {
      cout << usage;
      return;
    }
    if (!options.count(argv[i]) || i + 1 == argc)
      throw runtime_error(string("Unknown option or missing value: ") + argv[i]);
    options[argv[i]] = argv[i + 1];
  }
  for (const string &mode : {options["-m"], options["--validate-evaluator"]})
    if (!mode.empty() && mode != "holdem" && mode != "shortdeck")
      throw runtime_error("Unknown mode: " + mode);
  if (!options["--validate-evaluator"].empty())
    return Dic5Compairer::validate(options["-r"], options["--validate-evaluator"]);

  sui::SolverSettings settings;
  const char *environment = getenv("SUI_SOLVER_OPTIMIZATIONS");
  selectEngine(settings, !options["--optimizations"].empty() ? options["--optimizations"] : environment ? environment : "");
  settings.checkpointPath = options["--checkpoint"];
  settings.resumePath = options["--resume"];
  if (!options["--checkpoint-every"].empty()) {
    if (settings.checkpointPath.empty())
      throw runtime_error("--checkpoint-every requires --checkpoint");
    settings.checkpointEvery = positive(options["--checkpoint-every"], "checkpoint interval");
  }
  if (!options["--plan-storage"].empty() && options["--plan-storage"] != "1")
    throw runtime_error("Expected --plan-storage 1");
  Session session(options["-m"], options["-r"], settings, !options["--plan-storage"].empty());
  if (options["-i"].empty())
    return session.read(cin);
  ifstream input(options["-i"]);
  if (!input)
    throw runtime_error("Cannot open " + options["-i"]);
  session.read(input);
}
} // namespace

int main(int argc, const char **argv) {
  cout << setprecision(7);
  try {
    watchParent();
    run(argc, argv);
    return 0;
  } catch (const exception &error) {
    cerr << "Solver error: " << error.what() << endl;
    return 1;
  }
}
