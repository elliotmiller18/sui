#include "GameTree.h"
#include <algorithm>
#include <cmath>

using namespace std;

namespace {
using Node = unique_ptr<GameTreeNode>;

struct Builder {
    const TreeSettings& settings;
    const bool currentStreetOnly;
    struct State {
        int round;
        float commit[2];
    };

    static Node make(GameTreeNode::Type type) {
        auto node = make_unique<GameTreeNode>();
        node->type = type;
        return node;
    }

    // Chips to add for each distinct legal size, smallest first.
    vector<double> amounts(const State& state, int player, const vector<float>& sizes, bool raising) const {
        constexpr double epsilon = 0.000001, bigBlind = 1;
        const float own = state.commit[player], other = state.commit[1 - player];
        const float pot = max(own, other) * 2;
        const double available = settings.stack - own;
        const double call = max(0.0, double(other - own));
        vector<double> result;
        if (available <= call + epsilon) return result;
        auto add = [&](double amount) {
            amount = min(amount, available);
            // An all-in is legal below the minimum bet or raise.
            const double least = abs(amount - available) < epsilon ? 0 : raising ? 2 * call : bigBlind;
            if (amount <= call + epsilon || amount + epsilon < least) return;
            for (double previous : result)
                if (abs(previous - amount) < epsilon) return;
            result.push_back(amount);
        };
        const double threshold =
            settings.stack - (1 - settings.allinThreshold) * (settings.stack - settings.commit);
        for (float size : sizes) {
            const double amount = double(size) / 100 * pot + (raising ? call : 0);
            add(amount + own > threshold ? available : amount);
        }
        if (settings.sizes[player][state.round].allin) add(available);
        sort(result.begin(), result.end());
        return result;
    }

    // wagers counts this street's bets and raises.
    Node decision(const State& state, int player, int wagers, bool checked, bool donk) const {
        auto node = make(GameTreeNode::Action);
        node->player = player;
        auto add = [&](string action, Node child) {
            node->actions.push_back(std::move(action));
            node->children.push_back(std::move(child));
        };
        const auto& sizes = settings.sizes[player][state.round];
        auto wager = [&](const char* name, const vector<float>& menu) {
            for (double amount : amounts(state, player, menu, wagers > 0)) {
                State next = state;
                next.commit[player] += amount;
                add(name + to_string(amount), decision(next, 1 - player, wagers + 1, false, false));
            }
        };
        if (!wagers) {
            add("CHECK", checked ? nextStreet(state, false) : decision(state, 1 - player, 0, true, false));
            wager("BET ", donk ? sizes.donk : sizes.bet);
            return node;
        }
        State called = state;
        called.commit[player] = state.commit[1 - player];
        add("CALL", nextStreet(called, player == 1));
        if (wagers < settings.raiseLimit) wager("RAISE ", sizes.raise);
        auto fold = make(GameTreeNode::Fold);
        fold->payoff[player] = -state.commit[player];
        fold->payoff[1 - player] = state.commit[player];
        add("FOLD", std::move(fold));
        return node;
    }

    // An out-of-position caller who then leads makes a donk bet.
    Node nextStreet(State state, bool donk) const {
        if (state.round == 3) {
            auto node = make(GameTreeNode::Showdown);
            node->payoff[0] = node->payoff[1] = state.commit[0];
            return node;
        }
        auto node = make(GameTreeNode::Chance);
        if (currentStreetOnly) return node;
        ++state.round;
        node->children.push_back(state.commit[0] == settings.stack ? nextStreet(state, false)
                                                                   : decision(state, 1, 0, false, donk));
        return node;
    }
};
} // namespace

unique_ptr<GameTreeNode> buildTree(const TreeSettings& settings, bool currentStreetOnly) {
    const Builder builder{settings, currentStreetOnly};
    return builder.decision({settings.round, {settings.commit, settings.commit}}, 1, 0, false, false);
}
