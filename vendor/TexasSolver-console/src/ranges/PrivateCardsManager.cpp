//
// Created by Xuefeng Huang on 2020/1/31.
//

#include "ranges/PrivateCardsManager.h"
#include "ranges/RiverRangeManager.h"

PrivateCardsManager::PrivateCardsManager() {

}

PrivateCardsManager::PrivateCardsManager(vector<vector<PrivateCards>> private_cards, int player_number,
                                         uint64_t initialboard) {
    this->private_cards = private_cards;
    this->player_number = player_number;
    if (private_cards.size() != 2 || player_number != 2)
        throw runtime_error("Root range normalization requires two players");
    // Written for Sui. Precompute same-combo corrections once per range.
    for (int p = 0; p < 2; ++p) {
        int16_t index[52 * 52];
        std::fill_n(index, 52 * 52, -1);
        auto& opponents = private_cards[1 - p];
        for (size_t i = 0; i < opponents.size(); ++i)
            index[opponents[i].hashCode()] = i;
        for (auto& h : private_cards[p])
            foldHands[p].push_back({uint8_t(h.card1), uint8_t(h.card2), index[h.hashCode()]});
    }

    this->initialboard = initialboard;
    this->setRelativeProbs();
}

vector<PrivateCards>& PrivateCardsManager::getPreflopCards(int player) {
    return this->private_cards[player];
}

int PrivateCardsManager::indPlayer2Player(int from, int to, int index) const {
    const auto& hand = foldHands[from].at(index);
    return from == to ? index : hand.same;
}

void PrivateCardsManager::foldValues(int player, const vector<float>& reach, uint64_t board,
                                     float payoff, vector<float>& values, size_t live) const {
    // Reach is already zero for opponent hands blocked by a chance card.
    float blocked[52] = {}, total = 0;
    const auto& opponents = foldHands[1-player];
    auto add = [&](size_t i) {
        const auto& h = opponents[i];
        blocked[h.first] += reach[i];
        blocked[h.second] += reach[i];
        total += reach[i];
    };
    if (sparseFold(live, opponents.size())) {
        uint16_t gathered[maxPrivateHands];
        size_t count = 0;
        for (size_t i = 0; i < opponents.size(); ++i) {
            gathered[count] = i;
            count += reach[i] != 0.f;
        }
        for (size_t i = 0; i < count; ++i) add(gathered[i]);
    } else {
        for (size_t i = 0; i < opponents.size(); ++i) add(i);
    }
    const auto& hands = foldHands[player];
    for (size_t i = 0; i < hands.size(); ++i) {
        const auto& h = hands[i];
        if (board & ((1ULL << h.first) | (1ULL << h.second))) continue;
        const float same = h.same < 0 ? 0 : reach[h.same];
        values[i] = payoff * (total - blocked[h.first] - blocked[h.second] + same);
    }
}

vector<float> PrivateCardsManager::getInitialReachProb(int player, uint64_t initialboard) {
    int cards_len =  this->private_cards[player].size();
    vector<float> probs = vector<float>(cards_len);
    for(int i = 0;i < cards_len;i ++){
        PrivateCards pc = this->private_cards[player][i];
        if(Card::boardsHasIntercept(initialboard,Card::boardInts2long(pc.get_hands()))) {
            probs[i] = 0;
        }else{
            probs[i] = this->private_cards[player][i].weight;
        }
    }
    return probs;
}

void PrivateCardsManager::setRelativeProbs() {
    // Written for Sui: keep the compatibility sums used to normalize the
    // root deal. They are invariant across all iterations and policy checks.
    if (private_cards.size() != 2)
        throw runtime_error("Root range normalization requires two players");
    compatibleOpponentWeight.resize(private_cards.size());
    for (int player = 0; player < 2; ++player) {
        auto& hands = private_cards[player];
        const auto& opponents = private_cards[1 - player];
        auto& compatible = compatibleOpponentWeight[player];
        compatible.assign(hands.size(), 0);
        float total = 0;
        for (size_t i = 0; i < hands.size(); ++i) {
            const auto mask = hands[i].toBoardLong();
            if (!(mask & initialboard)) {
                const auto blocked = initialboard | mask;
                for (const auto& opponent : opponents) {
                    if (!(opponent.toBoardLong() & blocked))
                        compatible[i] += opponent.weight;
                }
            }
            hands[i].relative_prob = compatible[i] * hands[i].weight;
            total += hands[i].relative_prob;
        }
        if (total == 0)
            throw runtime_error("Starting ranges have no compatible deal with positive weight");
        for (auto& hand : hands)
            hand.relative_prob /= total;
    }
}

float PrivateCardsManager::rootExpectedValue(int player, const vector<float>& counterfactualValues) const {
    const auto& hands = private_cards.at(player);
    const auto& compatible = compatibleOpponentWeight.at(player);
    if (counterfactualValues.size() != hands.size())
        throw runtime_error("Root value count differs from starting range size");
    float ev = 0;
    for (size_t i = 0; i < hands.size(); ++i) {
        if (compatible[i] > 0)
            ev += counterfactualValues[i] * hands[i].relative_prob / compatible[i];
    }
    return ev;
}
