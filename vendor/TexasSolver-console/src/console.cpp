//
// Created by bytedance on 9.6.21.
//
#include "compairer/Dic5Compairer.h"
#include "tools/CommandLineTool.h"
#include "tools/SuiOptions.h"
#include "tools/argparse.hpp"
#include <cstdlib>
#if !defined(_WIN32)
#include <cerrno>
#include <csignal>
#include <thread>
#include <unistd.h>
#endif

// GUI lifetime is an OS pipe, not a termination callback or an iteration check.
// A crashed GUI closes its last writer, including during allocation/BR/export.
static void watchSuiParent() {
  const char* enabled=std::getenv("SUI_SOLVER_PARENT_PIPE");
  if (!enabled || std::string(enabled)!="1") return;
#if !defined(_WIN32)
  const char* value=std::getenv("SUI_SOLVER_PARENT_PID");
  char* end=nullptr;
  long parent=value ? std::strtol(value,&end,10) : 0;
  if(parent<=1 || !end || *end || getppid()!=parent)
    throw std::runtime_error("GUI parent exited before solver startup");
  // Written for Sui by us: the preview reader and lifetime writer can
  // disappear together. Let the lifetime watcher log and exit on EOF
  // even if an in-flight preview write encounters the closed pipe first.
  if (std::getenv("SUI_SOLVER_PREVIEW_STDOUT")) std::signal(SIGPIPE, SIG_IGN);
  std::cout << "SUI_PARENT_GUARD: " << getpid() << " parent " << parent << std::endl;
  std::thread([] {
    char byte;
    for (;;) {
      ssize_t count=::read(STDIN_FILENO,&byte,1);
      if(count>0 || (count<0 && errno==EINTR)) continue;
      const char message[]="SUI_PARENT_EXIT: GUI lifetime pipe closed; stopping solver.\n";
      ::write(STDERR_FILENO,message,sizeof(message)-1);
      // Do not wait for CFR, OpenMP, destructors or allocator locks to unwind.
      ::_exit(125);
    }
  }).detach();
#else
  throw std::runtime_error("GUI parent lifetime guard is unavailable on this platform");
#endif
}

int main(int argc, const char **argv) {
  // Written for Sui by us: report rejected/invalid solves without an abort
  // signal.
  try {
    watchSuiParent();
    for (int i = 1; i < argc; ++i)
      if (string(argv[i]) == "--help") {
        cout << "console_solver -i INPUT -r RESOURCES [-m holdem|shortdeck]\n"
             << "  --optimizations baseline|flat|safe|memory|all|FLAG[,no-FLAG]...\n"
             << "  flat,compact-river rounds future river averages in RAM\n"
             << "  --checkpoint FILE [--checkpoint-every N] --resume FILE\n"
             << "  --plan-storage 1 (estimate first solve without training)\n"
             << "  --validate-evaluator holdem|shortdeck\n"
             << "Omit --optimizations for flat. See "
                "docs/solver-optimization-experiments.md.\n";
        return 0;
      }
    ArgumentParser parser;

    parser.addArgument("-i", "--input_file", 1, true);
    parser.addArgument("-r", "--resource_dir", 1, true);
    parser.addArgument("-m", "--mode", 1, true);

    parser.addArgument("--optimizations", 1, true);
    parser.addArgument("--validate-evaluator", 1, true);
    parser.addArgument("--checkpoint", 1, true);
    parser.addArgument("--checkpoint-every", 1, true);
    parser.addArgument("--resume", 1, true);
    parser.addArgument("--plan-storage", 1, true);
    parser.parse(argc, argv);
    auto optimizations = parser.retrieve<string>("optimizations");
    if (optimizations.empty()) {
      if (const char *value = std::getenv("SUI_SOLVER_OPTIMIZATIONS"))
        optimizations = value;
    }
    auto every = parser.retrieve<string>("checkpoint-every");
    if (!every.empty()) {
      size_t used = 0;
      sui::checkpointEvery = stoi(every, &used);
      if (used != every.size() || sui::checkpointEvery < 1)
        throw runtime_error("Invalid checkpoint interval");
    }
    sui::checkpointPath = parser.retrieve<string>("checkpoint");
    if (sui::checkpointEvery && !sui::checkpointPath.size())
      throw runtime_error("--checkpoint-every requires --checkpoint");
    sui::resumePath = parser.retrieve<string>("resume");
    const auto plan = parser.retrieve<string>("plan-storage");
    if (!plan.empty() && plan != "1") throw runtime_error("Expected --plan-storage 1");
    sui::planOnly = plan == "1";
    sui::configure(optimizations.empty() ? "flat" : optimizations);
    cout << "SUI_OPTIMIZATIONS: " << sui::configuration() << endl;

    string input_file = parser.retrieve<string>("input_file");
    string resource_dir = parser.retrieve<string>("resource_dir");
    if (resource_dir.empty()) {
      resource_dir = "./resources";
    }
    string mode = parser.retrieve<string>("mode");
    if (mode.empty()) {
      mode = "holdem";
    }
    if (mode != "holdem" && mode != "shortdeck")
      throw runtime_error(
          fmt::format("mode {} error, not in ['holdem','shortdeck']", mode));

    auto validate = parser.retrieve<string>("validate-evaluator");
    if (!validate.empty()) {
      if (validate != "holdem" && validate != "shortdeck")
        throw runtime_error("Unknown evaluator validation mode");
      Dic5Compairer::validateDictionary(
          resource_dir + "/compairer/card5_dic_sorted" +
              (validate == "shortdeck" ? "_shortdeck" : "") + ".txt",
          validate == "shortdeck" ? 376993 : 2598961);
      return 0;
    }
    if (input_file.empty()) {
      CommandLineTool clt = CommandLineTool(mode, resource_dir);
      clt.startWorking();
    } else {
      cout << "EXEC FROM FILE" << endl;
      CommandLineTool clt = CommandLineTool(mode, resource_dir);
      clt.execFromFile(input_file);
    }
    return 0;
  } catch (const sui::PlanComplete &) {
    return 0;
  } catch (const std::exception &error) {
    cerr << "Solver error: " << error.what() << endl;
    return 1;
  }
}
