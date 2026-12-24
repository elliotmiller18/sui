#ifndef TEXASSOLVER_GAMETREE_H
#define TEXASSOLVER_GAMETREE_H
#include <map>
#include <memory>
#include <string>
#include <vector>

// Player 0 is in position and player 1 out of position.
struct GameTreeNode {
    enum Type { Action, Chance, Showdown, Fold };
    Type type;

    // Action nodes have one child per action. Chance nodes have one child,
    // shared by every card, or none when only the current street is built.
    int player = -1;
    std::vector<std::string> actions;
    std::vector<std::unique_ptr<GameTreeNode>> children;
    // Fixed mixes by range position. Only current-street decisions have them.
    std::map<size_t, std::vector<float>> lockedHands;

    // Fold: each player's result. Showdown: what each player wins or loses.
    float payoff[2] = {0, 0};
};

struct StreetSizes {
    std::vector<float> bet, raise, donk; // percent of the pot
    bool allin = false;
};

struct TreeSettings {
    int round = 1;     // 1 flop, 2 turn, 3 river
    float commit = 5;  // each player's half of the starting pot
    float stack = 25;  // effective stack, including commit
    int raiseLimit = 4; // bets and raises per street
    float allinThreshold = 0.67;
    StreetSizes sizes[2][4]; // by player and round
};

std::unique_ptr<GameTreeNode> buildTree(const TreeSettings& settings, bool currentStreetOnly);

#endif //TEXASSOLVER_GAMETREE_H
