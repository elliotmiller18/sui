#ifndef TEXASSOLVER_RIVERRANGEMANAGER_H
#define TEXASSOLVER_RIVERRANGEMANAGER_H
#include "Card.h"
#include "compairer/Dic5Compairer.h"
#include <array>
#include <memory>
#include <mutex>
#include <vector>

struct RiverComb {
    uint16_t rank;
    uint16_t reach_prob_index; // position in the player's range
    uint8_t card1, card2;
};

// Each player's unblocked hands on each river, weakest first. Lists are built
// on first use and shared by every betting line that reaches the board.
class RiverRangeManager {
public:
    RiverRangeManager(std::shared_ptr<Dic5Compairer> evaluator, uint64_t initialBoard)
        : evaluator(std::move(evaluator)), initialBoard(initialBoard) {}
    const std::vector<RiverComb>& getRiverCombos(int player, const std::vector<PrivateCards>& range, uint64_t board);

private:
    struct Slot {
        std::once_flag built;
        std::vector<RiverComb> combos;
    };
    // The starting board, or one of 52 cards or 1326 pairs dealt after it.
    static constexpr int runouts = 1 + 52 + 1326;
    std::array<Slot, 2 * runouts> slots;
    std::shared_ptr<Dic5Compairer> evaluator;
    uint64_t initialBoard;
};

#endif //TEXASSOLVER_RIVERRANGEMANAGER_H
