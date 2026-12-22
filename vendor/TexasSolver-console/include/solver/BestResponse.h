//
// Created by Xuefeng Huang on 2020/2/1.
//

#ifndef TEXASSOLVER_BESTRESPONSE_H
#define TEXASSOLVER_BESTRESPONSE_H
#include <omp.h>
#include <unordered_map>
#include <ranges/PrivateCards.h>
#include <compairer/Compairer.h>
#include <Deck.h>
#include <ranges/RiverRangeManager.h>
#include <ranges/PrivateCardsManager.h>
#include <trainable/CfrPlusTrainable.h>
#include <trainable/DiscountedCfrTrainable.h>
#include <nodes/ChanceNode.h>
#include <nodes/TerminalNode.h>
#include <nodes/ShowdownNode.h>
#include <tools/utils.h>

using namespace std;

namespace sui { class FlatSolver; }

class BestResponse {
public:
    // Written for Sui: evaluates the flat engine's state when present.
    sui::FlatSolver* flat = nullptr;
private:
    Deck& deck;
    // player -> preflop combos
    vector<vector<PrivateCards>>& private_combos;
    vector<int> player_hands;
    int player_number;
    RiverRangeManager& rrm;
    PrivateCardsManager& pcm;
    bool debug;
    vector<vector<float>> reach_probs;
    int nthreads;
public:
    BestResponse(
            vector<vector<PrivateCards>>& private_combos,
            int player_number,
            PrivateCardsManager& pcm,
            RiverRangeManager& rrm,
            Deck& deck,
            bool debug,
            int color_iso_offset[][4],
            GameTreeNode::GameRound split_round,
            int nthreads = 1
            );
    float printExploitability(shared_ptr<GameTreeNode> root, int iterationCount, float initial_pot, uint64_t initialBoard);

    // Evaluate the average policy, without best-response maximization or training.
    unordered_map<const GameTreeNode*, json> policyEvs(shared_ptr<GameTreeNode> root, uint64_t board);
private:
    bool policyMode = false;
    unordered_map<const GameTreeNode*, json> policyValues;
    void recordPolicy(const GameTreeNode& node, int player, const vector<float>& value, const vector<float>& opponentReach, uint64_t board);
    vector<float> bestResponse(shared_ptr<GameTreeNode> node, int player, const vector<float>& opponentReach, uint64_t board,int deal);
    vector<float> chanceBestReponse(shared_ptr<ChanceNode> node, int player, const vector<float>& opponentReach, uint64_t current_board,int deal);
    vector<float> actionBestResponse(shared_ptr<ActionNode> node, int player, const vector<float>& opponentReach, uint64_t board,int deal);
    vector<float> terminalBestReponse(shared_ptr<TerminalNode> node, int player, const vector<float>& opponentReach, uint64_t board,int deal);
    vector<float> showdownBestResponse(shared_ptr<ShowdownNode> node, int player, const vector<float>& opponentReach,uint64_t board,int deal);
    int color_iso_offset[52 * 52 * 2][4];
    GameTreeNode::GameRound split_round;
};


#endif //TEXASSOLVER_BESTRESPONSE_H
