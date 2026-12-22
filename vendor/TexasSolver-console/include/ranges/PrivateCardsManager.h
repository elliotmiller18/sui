//
// Created by Xuefeng Huang on 2020/1/31.
//

#ifndef TEXASSOLVER_PRIVATECARDSMANAGER_H
#define TEXASSOLVER_PRIVATECARDSMANAGER_H
#include "PrivateCards.h"

class PrivateCardsManager {
private:
    vector<vector<PrivateCards>> private_cards;
    int player_number;
    uint64_t initialboard;
    struct FoldHand {
        uint8_t first, second;
        int16_t same;
    };
    vector<FoldHand> foldHands[2];
    // Written for Sui: fixed root range weights, indexed like private_cards.
    vector<vector<float>> compatibleOpponentWeight;
public:
    PrivateCardsManager();
    PrivateCardsManager(vector<vector<PrivateCards>> private_cards,int player_number,uint64_t initialboard);
    vector<PrivateCards>& getPreflopCards(int player);
    int indPlayer2Player(int from_player,int to_player,int index) const;
    void foldValues(int player, const vector<float>& reach, uint64_t board,
                    float payoff, vector<float>& values, size_t live) const;
    vector<float> getInitialReachProb(int player,uint64_t initialboard);
    void setRelativeProbs();
    float rootExpectedValue(int player, const vector<float>& counterfactualValues) const;
};

#endif //TEXASSOLVER_PRIVATECARDSMANAGER_H
