#include "ranges/RiverRangeManager.h"
#include <algorithm>
#include <stdexcept>

const std::vector<RiverComb>& RiverRangeManager::getRiverCombos(int player, const std::vector<PrivateCards>& range,
                                                                uint64_t board) {
    const uint64_t dealt = board & ~initialBoard;
    const int count = __builtin_popcountll(dealt);
    if ((board & initialBoard) != initialBoard || count > 2) throw std::runtime_error("Board outside the river cache");
    int key = 0;
    if (count) {
        const int low = __builtin_ctzll(dealt), high = 63 - __builtin_clzll(dealt);
        key = count == 1 ? 1 + low : 53 + high * (high - 1) / 2 + low;
    }
    auto& slot = slots.at(player * runouts + key);
    std::call_once(slot.built, [&] {
        slot.combos.reserve(range.size());
        for (size_t i = 0; i < range.size(); ++i) {
            const auto& hand = range[i];
            if (!(hand.mask() & board))
                slot.combos.push_back({uint16_t(evaluator->rank(hand.mask() | board)), uint16_t(i),
                                       uint8_t(hand.card1), uint8_t(hand.card2)});
        }
        std::sort(slot.combos.begin(), slot.combos.end(), [](auto& a, auto& b) { return a.rank > b.rank; });
    });
    return slot.combos;
}
