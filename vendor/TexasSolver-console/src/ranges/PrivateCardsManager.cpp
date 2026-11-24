//
// Created by Xuefeng Huang on 2020/1/31.
//

#include "ranges/PrivateCardsManager.h"

PrivateCardsManager::PrivateCardsManager() {

}

PrivateCardsManager::PrivateCardsManager(vector<vector<PrivateCards>> private_cards, int player_number,
                                         uint64_t initialboard) {
    this->private_cards = private_cards;
    this->player_number = player_number;
    this->card_player_index = vector<vector<int>>(52 * 52);
    for(int i = 0;i < 52 * 52;i ++){
        this->card_player_index[i] = vector<int>(this->player_number,-1);
    }

    // 用一个二维数组记录每个Private Combo的对应index,方便从一方的手牌找对方的同名卡牌的index
    for(int player_id = 0;player_id < player_number;player_id ++){
        vector<PrivateCards> privateCombos = private_cards[player_id];
        for(int i = 0;i < privateCombos.size();i ++){
            PrivateCards one_private_combo = privateCombos[i];
            this->card_player_index[one_private_combo.hashCode()][player_id] = i;
        }
    }

    this->initialboard = initialboard;
    this->setRelativeProbs();
}

vector<PrivateCards>& PrivateCardsManager::getPreflopCards(int player) {
    return this->private_cards[player];
}

int PrivateCardsManager::indPlayer2Player(int from_player, int to_player, int index) {
    if(index < 0 || index >= this->getPreflopCards(from_player).size()) throw runtime_error("index out of range");
    //PrivateCards player_combo = this->getPreflopCards(from_player)[index];
    int to_player_index = this->card_player_index[this->private_cards[from_player][index].hashCode()][to_player];
    if(to_player_index == -1){
        return -1;
    }else {
        return to_player_index;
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
