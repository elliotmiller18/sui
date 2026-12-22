#include "solver/ChanceWork.h"
#include "tools/SuiOptions.h"
#include "solver/FlatSolver.h"
//
// Created by Xuefeng Huang on 2020/2/1.
//

#include "solver/BestResponse.h"
//#define DEBUG;

BestResponse::BestResponse(vector<vector<PrivateCards>> &private_combos, int player_number,
                           PrivateCardsManager &pcm, RiverRangeManager &rrm, Deck &deck, bool debug,int color_iso_offset[][4],GameTreeNode::GameRound split_round,int nthreads)
                           :rrm(rrm),pcm(pcm),private_combos(private_combos),deck(deck){
    this->player_number = player_number;
    this->debug = debug;

#ifdef DEBUG
    if(private_combos.size() != player_number)
        throw runtime_error(
                fmt::format("river combo length NE player nunber: {} -- {}",private_combos.size(),player_number)
        );
#endif
    player_hands = vector<int>(player_number);
    for(int i = 0;i < player_number;i ++) {
        player_hands[i] = private_combos[i].size();
    }
    this->nthreads = nthreads;
    for(int i = 0;i < 52 * 52 * 2;i ++){
        for(int j = 0;j < 4;j ++){
            this->color_iso_offset[i][j] = color_iso_offset[i][j];
        }
    }
    this->split_round = split_round;
    omp_set_num_threads(this->nthreads);
}

float BestResponse::printExploitability(shared_ptr<GameTreeNode> root, int iterationCount, float initial_pot,
                                        uint64_t initialBoard) {
    if(this->reach_probs.empty())
        this->reach_probs = vector<vector<float>> (this->player_number);

    cout << (fmt::format("Iter: {}",iterationCount)) << endl;
    float exploitible = 0;
    // 构造双方初始reach probs(按照手牌weights)
    for (int player_id = 0; player_id < this->player_number; player_id++) {
        if(reach_probs[player_id].empty()) {
            reach_probs[player_id] = vector<float>(private_combos[player_id].size());
        }
        for (int hc = 0; hc < private_combos[player_id].size(); hc++)
            reach_probs[player_id][hc] = private_combos[player_id][hc].weight;
    }

    for (int player_id = 0; player_id < this->player_number; player_id++) {
        const auto values = flat ? flat->run(sui::FlatSolver::BestResponse, player_id, 0) : bestResponse(root, player_id, reach_probs[1 - player_id], initialBoard, 0);
        float player_exploitability = pcm.rootExpectedValue(player_id, values);
        exploitible += player_exploitability;
        cout << (fmt::format("player {} exploitability {}", player_id, player_exploitability)) << endl;
    }
    float total_exploitability = exploitible / this->player_number / initial_pot * 100;
    cout << (fmt::format("Total exploitability {} precent", total_exploitability)) << endl;
    return total_exploitability;
}

vector<float> BestResponse::bestResponse(shared_ptr<GameTreeNode> node, int player,const vector<float>& opponentReach,
                                         uint64_t board,int deal) {
    if (node->getType() == GameTreeNode::ACTION) {
        shared_ptr<ActionNode> action_node = (sui::options.dispatch ? std::static_pointer_cast<ActionNode>(node) : std::dynamic_pointer_cast<ActionNode>(node));
        return actionBestResponse(action_node, player, opponentReach, board, deal);
    } else if (node->getType() == GameTreeNode::SHOWDOWN) {
        shared_ptr<ShowdownNode> showdown_node = (sui::options.dispatch ? std::static_pointer_cast<ShowdownNode>(node) : std::dynamic_pointer_cast<ShowdownNode>(node));
        return showdownBestResponse(showdown_node, player, opponentReach, board, deal);
    } else if (node->getType() == GameTreeNode::TERMINAL) {
        shared_ptr<TerminalNode> terminal_node = (sui::options.dispatch ? std::static_pointer_cast<TerminalNode>(node) : std::dynamic_pointer_cast<TerminalNode>(node));
        return terminalBestReponse(terminal_node, player, opponentReach, board, deal);
    } else if (node->getType() == GameTreeNode::CHANCE) {
        shared_ptr<ChanceNode> chance_node = (sui::options.dispatch ? std::static_pointer_cast<ChanceNode>(node) : std::dynamic_pointer_cast<ChanceNode>(node));
        return chanceBestReponse(chance_node, player, opponentReach, board, deal);
    }else
        throw runtime_error("Node type not understood ");
}

vector<float>
BestResponse::chanceBestReponse(shared_ptr<ChanceNode> node, int player,const vector<float>& opponentReach,
                                uint64_t current_board, int deal) {
    vector<Card>& cards = this->deck.getCards();

    int card_num = node->getCards().size();
    // 可能的发牌情况,2代表每个人的holecard是两张
    int possible_deals = node->getCards().size() - __builtin_popcountll(current_board) - 2;

    vector<float> chance_utility = vector<float>(player_hands[player]);
    fill(chance_utility.begin(),chance_utility.end(),0);

    // Written for Sui by us: each parallel card branch owns only its local reach buffers.
    // 遍历每一种发牌的可能性

    vector<vector<float>> results(node->getCards().size());

    const auto one_child = node->getChildren();
    auto visitCard = [&](int card) {
        Card one_card = node->getCards()[card];
        uint64_t card_long = Card::boardInt2long(one_card.getCardInt());

        // 不可能发出和board重复的牌，对吧
        if (Card::boardsHasIntercept(card_long, current_board)) return;
        if(this->color_iso_offset[deal][one_card.getCardInt() % 4] < 0) return;

        // Only opponent reach enters counterfactual values. The hero's
        // range determines output size, but has no weights to propagate.
        const auto& opponent = private_combos[1 - player];
        sui::Scratch<float> next(opponent.size());
        for (size_t h = 0; h < opponent.size(); ++h)
            next.value[h] = (opponent[h].toBoardLong() & card_long)
                ? 0.f : opponentReach[h] / possible_deals;

        uint64_t new_board_long = current_board | card_long;

        int new_deal;
        if(deal == 0){
            new_deal = card + 1;
        } else if (deal > 0 && deal <= card_num){
            int origin_deal = deal - 1;
#ifdef DEBUG
            if(origin_deal == card) throw runtime_error("deal should not be equal");
#endif
            new_deal = card_num * origin_deal + card;
            new_deal += (1 + card_num);
        } else{
            throw runtime_error(fmt::format("deal out of range : {} ",deal));
        }
        // Written for Sui by us: move the returned utility directly into the result slot.
        results[one_card.getNumberInDeckInt()] = this->bestResponse(one_child, player, next.value, new_board_long,new_deal);
    };
    sui::forEachCard(node->getCards().size(), visitCard);

    for(int card = 0;card < node->getCards().size();card ++) {
        Card *one_card = const_cast<Card *>(&(node->getCards()[card]));
        vector<float> copied_utility;
        const vector<float>* selected = &results[one_card->getNumberInDeckInt()];
        int offset = this->color_iso_offset[deal][one_card->getCardInt() % 4];
        if(offset < 0) {
            int rank1 = one_card->getCardInt() % 4;
            int rank2 = rank1 + offset;
#ifdef DEBUG
            if(rank2 < 0) throw runtime_error("rank error");
#endif
            // TODO 这里需要调换一下颜色,根据offset
            copied_utility = results[one_card->getNumberInDeckInt() + offset];
            exchange_color(copied_utility,private_combos[player],rank1,rank2);
            selected = &copied_utility;
        }else{
            if(!sui::options.brCopy){ copied_utility = *selected; selected=&copied_utility; }
        }

        const auto& child_utility=*selected;
        if(child_utility.empty())
            continue;
#ifdef DEBUG
        if(child_utility.size() != chance_utility.size()) throw runtime_error("length not match3 ");
#endif
        for(int i = 0;i < child_utility.size();i ++)
            chance_utility[i] += (child_utility)[i];
    }

    return chance_utility;
}

void BestResponse::recordPolicy(const GameTreeNode& node, int player, const vector<float>& value,
                                const vector<float>& opponentReach, uint64_t board) {
    json values=json::object(), masses=json::object();
    for(size_t h=0;h<value.size();++h) {
        auto &hand=private_combos[player][h];
        if(Card::boardsHasIntercept(hand.toBoardLong(),board)) continue;
        double mass=0;
        for(size_t j=0;j<private_combos[1-player].size();++j) {
            auto &opponent=private_combos[1-player][j];
            if(!Card::boardsHasIntercept(opponent.toBoardLong(),board|hand.toBoardLong()))
                mass += opponentReach[j];
        }
        if(mass>0) { values[hand.toString()]=value[h]/mass; masses[hand.toString()]=mass; }
    }
    policyValues[&node]={{"ev",values},{"ev_mass",masses}};
}

unordered_map<const GameTreeNode*, json> BestResponse::policyEvs(shared_ptr<GameTreeNode> root, uint64_t board) {
    policyValues.clear();
    if(flat) {
        for(int p=0;p<2;++p) {
            const sui::FlatSolver::Visit visit=[&](ActionNode& node,const vector<float>& value,const vector<float>& reach) {
                recordPolicy(node,p,value,reach,board);
            };
            flat->run(sui::FlatSolver::Policy,p,0,&visit);
        }
        return std::move(policyValues);
    }
    vector<vector<float>> reach(2);
    for(int p=0;p<2;++p) for(auto &hand:private_combos[p]) reach[p].push_back(hand.weight);
    policyMode = true;
    for(int p=0;p<2;++p) bestResponse(root,p,reach[1-p],board,0);
    policyMode = false;
    return std::move(policyValues);
}

vector<float>
BestResponse::actionBestResponse(shared_ptr<ActionNode> node, int player, const vector<float>& opponentReach,
                                 uint64_t board, int deal) {
    if(policyMode && player == node->getPlayer()) {
        // Counterfactual values follow both players' exported average strategies.
        // Only retain current-street values; future boards use the existing evaluator scratch.
        auto state = node->getTrainable(deal,false);
        const size_t n = private_combos[player].size(), actions = node->getChildrens().size();
        auto strategy = state ? state->getAverageStrategy() : vector<float>(actions*n,1.0/actions);
        node->applyLocks(strategy);
        vector<float> value(n,0);
        for(size_t a=0;a<actions;++a) {
            auto child = bestResponse(node->getChildrens()[a],player,opponentReach,board,deal);
            for(size_t h=0;h<n;++h) value[h] += strategy[a*n+h]*child[h];
        }
        if(deal==0) recordPolicy(*node,player,value,opponentReach,board);
        return value;
    }
    if(player == node->getPlayer()){
        // 如果是自己在做决定，那么肯定选对自己的最有利的，反之对于对方来说，这个就是我方expliot了对方,
        // 这里可以当成"player"做决定的时候，action prob是0-1分布，因为需要使用最好的策略去expliot对方，最好的策略一定是ont-hot的
        vector<float> my_exploitability = vector<float>(player_hands[player]);

        vector<float> fixedValues(node->lockedHands.size());
        size_t actionIndex = 0;
        bool first_action_flag = true;
        for(shared_ptr<GameTreeNode> one_node:node->getChildrens()){
            const vector<float>& node_ev = this->bestResponse(one_node,player,opponentReach,board,deal);
            size_t row = 0;
            for (const auto& lock : node->lockedHands)
                fixedValues[row++] += lock.second[actionIndex] * node_ev[lock.first];
            ++actionIndex;
            if(first_action_flag){
                my_exploitability.assign(node_ev.begin(),node_ev.end());
                first_action_flag = false;
            }else {
                for (int i = 0;i < node_ev.size();i ++) {
                    my_exploitability[i] = max(my_exploitability[i],node_ev[i]);
                }
            }
        }
        if(this->debug) {
            cout << ("[action]") << endl;
            node->printHistory();
            //cout << (Arrays.toString(my_exploitability));
        }
        size_t row = 0;
        for (const auto& lock : node->lockedHands)
            my_exploitability[lock.first] = fixedValues[row++];
        return my_exploitability;
    }else{
        // 如果是别人做决定，那么就按照别人的策略加权算出一个 ev
        vector<float> total_payoffs = vector<float>(player_hands[player]);
        fill(total_payoffs.begin(),total_payoffs.end(),0);
        auto trainableOwner=sui::options.borrowState?nullptr:node->getTrainable(deal,!policyMode && !sui::options.lazyBr);
        auto*trainable=sui::options.borrowState?node->borrowTrainable(deal,!policyMode && !sui::options.lazyBr):trainableOwner.get();
#ifdef DEBUG
        if(trainable == nullptr && !sui::options.lazyBr){
            throw runtime_error("null trainable");
        }
#endif
        vector<float> node_strategy = trainable ? trainable->getAverageStrategy() : vector<float>(node->getActions().size()*opponentReach.size(),1.0/node->getActions().size());
        node->applyLocks(node_strategy);
#ifdef DEBUG
        if(node_strategy.size() != node->getChildrens().size() * opponentReach.size()) {
            throw runtime_error(fmt::format("strategy size not match {} - {}",
                                                     node_strategy.size(), node->getChildrens().size() * opponentReach.size()));
        }
#endif

        // Written for Sui: only the acting seat's reach changes between siblings.
        sui::Scratch<float> next(opponentReach.size());
        for (size_t action_ind = 0; action_ind < node->getChildrens().size(); ++action_ind) {
            for (size_t hand = 0; hand < opponentReach.size(); ++hand) {
                next.value[hand] = opponentReach[hand] * node_strategy[action_ind * opponentReach.size() + hand];
            }

            shared_ptr<GameTreeNode> one_child = node->getChildrens()[action_ind];

#ifdef DEBUG
            if (one_child == nullptr)
                throw runtime_error("child node not found");
#endif
            const vector<float>& action_payoffs = this->bestResponse(one_child,player,next.value,board,deal);

#ifdef DEBUG
            if (action_payoffs.size() != total_payoffs.size())
                throw runtime_error(
                        fmt::format(
                                "length not match between action payoffs and total payoffs {} -- {}",
                                action_payoffs.size(),total_payoffs.size()
                        )
                );
#endif

            for(int i = 0 ;i < total_payoffs.size();i ++){
                total_payoffs[i] += action_payoffs[i];//  * node_strategy[i] 的动作实际上已经在递归的时候做过了，所以这里不需要乘
            }
        }
        if(this->debug) {
            cout << ("[action]") << endl;
            node->printHistory();
            //System.out.println(Arrays.toString(total_payoffs));
        }
        return total_payoffs;
    }
}

vector<float>
BestResponse::terminalBestReponse(shared_ptr<TerminalNode> node, int player, const vector<float>& opponentReach,
                                  uint64_t board, int deal) {
    const size_t live = countLive(opponentReach);
    if (deadLeaf(live)) return vector<float>(this->player_hands[player]);
    uint64_t board_long = board;
    int oppo = 1 - player;
    const auto player_combs = this->rrm.getRiverCombos(player,this->pcm.getPreflopCards(player),board);  //this.river_combos[player];
    const auto oppo_combs = this->rrm.getRiverCombos(1 - player,this->pcm.getPreflopCards(1 - player),board);  //this.river_combos[player];

    float player_payoff = sui::options.scalar ? node->payoff(player) : node->get_payoffs()[player];

    vector<float> payoffs = vector<float>(this->player_hands[player]);


#ifdef DEBUG
    if(this->player_number != 2) throw runtime_error("player NE 2 not supported");
#endif
    // 对手的手牌可能需要和其reach prob一样长
    sui::CardSums oppo_card_sum(sui::options.stack);

    //用于记录对手总共的手牌绝对prob之和
    float oppo_prob_sum = 0;

    const vector<float>& oppo_reach_prob = opponentReach;
    if (sui::options.leaf && player_combs.entry->range && oppo_combs.entry->range) {
        // Keep BR's original rank order, distinct from the CFR fold sum.
        auto add = [&](const auto& h, float w) {
            oppo_prob_sum += w;
            oppo_card_sum[h.card1] += w;
            oppo_card_sum[h.card2] += w;
        };
        if (sparseFold(live, opponentReach.size())) {
            LiveHand gathered[maxPrivateHands];
            const size_t count = gatherLive(opponentReach, oppo_combs.entry->compact, gathered);
            for (size_t i = 0; i < count; ++i) add(gathered[i], gathered[i].weight);
        } else {
            for (const auto& h : oppo_combs.entry->compact) add(h, opponentReach[h.reach_prob_index]);
        }
        for (const auto& h : player_combs.entry->compact) {
            const int same = pcm.indPlayer2Player(player, oppo, h.reach_prob_index);
            payoffs[h.reach_prob_index] =
                (oppo_prob_sum - oppo_card_sum[h.card1] - oppo_card_sum[h.card2]
                 + (same < 0 ? 0.f : opponentReach[same])) * player_payoff;
        }
        return payoffs;
    }
    for(int oppo_hand = 0;oppo_hand < oppo_combs.size(); oppo_hand ++){
        const auto& one_hc = oppo_combs[oppo_hand];
        uint64_t one_hc_long  = (sui::options.masks ? one_hc.private_cards.toBoardLong() : Card::boardInts2long(one_hc.private_cards.get_hands()));

        // 如果对手手牌和public card有重叠，那么这组牌不可能存在
        if(Card::boardsHasIntercept(one_hc_long,board_long)){
            continue;
        }

        oppo_prob_sum += oppo_reach_prob[one_hc.reach_prob_index];
        oppo_card_sum[one_hc.private_cards.card1] += oppo_reach_prob[one_hc.reach_prob_index];
        oppo_card_sum[one_hc.private_cards.card2] += oppo_reach_prob[one_hc.reach_prob_index];
    }


    for(int player_hand = 0;player_hand < player_combs.size();player_hand ++) {
        const auto& player_hc = player_combs[player_hand];
        uint64_t player_hc_long = (sui::options.masks ? player_hc.private_cards.toBoardLong() : Card::boardInts2long(player_hc.private_cards.get_hands()));
        if(Card::boardsHasIntercept(player_hc_long,board_long)){
            payoffs[player_hand] = 0;
        }else{
            int oppo_hand = this->pcm.indPlayer2Player(player,oppo,player_hc.reach_prob_index);
            float add_reach_prob;
            if(oppo_hand == -1){
                add_reach_prob = 0;
            }else{
                add_reach_prob = oppo_reach_prob[oppo_hand];
            }
            payoffs[player_hc.reach_prob_index] = (oppo_prob_sum
                                                   - oppo_card_sum[player_hc.private_cards.card1]
                                                   - oppo_card_sum[player_hc.private_cards.card2]
                                                   + add_reach_prob
                                                  ) * player_payoff;
        }
    }

    if(this->debug) {
        cout << ("[terminal]") << endl;
        node->printHistory();
        //System.out.println(Arrays.toString(payoffs));
    }
    return payoffs;
}

vector<float>
BestResponse::showdownBestResponse(shared_ptr<ShowdownNode> node, int player,const vector<float>& opponentReach,
                                   uint64_t board, int deal) {
#ifdef DEBUG
    if(this->player_number != 2) throw runtime_error("player number is not 2");
#endif
    const size_t live = countLive(opponentReach);
    if (deadLeaf(live)) return vector<float>(this->player_hands[player]);

    int oppo = 1 - player;
    const auto player_combs = this->rrm.getRiverCombos(player,this->pcm.getPreflopCards(player),board);  //this.river_combos[player];
    const auto oppo_combs = this->rrm.getRiverCombos(1 - player,this->pcm.getPreflopCards(1 - player),board);  //this.river_combos[player];

    float win_payoff = (sui::options.scalar ? node->get_payoffs(ShowdownNode::ShowDownResult::NOTTIE,player,player) : node->get_payoffs(ShowdownNode::ShowDownResult::NOTTIE,player)[player]);
    float lose_payoff = (sui::options.scalar ? node->get_payoffs(ShowdownNode::ShowDownResult::NOTTIE,1-player,player) : node->get_payoffs(ShowdownNode::ShowDownResult::NOTTIE,1-player)[player]);

    vector<float> payoffs = vector<float>(player_hands[player]);

    // 计算胜利时的payoff
    if (sui::options.leaf && player_combs.entry->range && oppo_combs.entry->range) {
        compactShowdown(payoffs, opponentReach, player_combs.entry->compact,
                        oppo_combs.entry->compact, win_payoff, lose_payoff, live);
        return payoffs;
    }

    float winsum = 0;
    sui::CardSums card_winsum(sui::options.stack);
    for(int i = 0;i < card_winsum.size();i ++) card_winsum[i] = 0;

    int j = 0;
    //if(player_combs.length != oppo_combs.length) throw new RuntimeException("");

    for(int i = 0;i < player_combs.size();i ++){
        const auto& one_player_comb = player_combs[i];
        while (j < oppo_combs.size() && one_player_comb.rank < oppo_combs[j].rank){
            const auto& one_oppo_comb = oppo_combs[j];
            winsum += opponentReach[one_oppo_comb.reach_prob_index];

            card_winsum[one_oppo_comb.private_cards.card1] += opponentReach[one_oppo_comb.reach_prob_index];
            card_winsum[one_oppo_comb.private_cards.card2] += opponentReach[one_oppo_comb.reach_prob_index];
            j ++;
        }
        payoffs[one_player_comb.reach_prob_index] = (winsum
                                                     - card_winsum[one_player_comb.private_cards.card1]
                                                     - card_winsum[one_player_comb.private_cards.card2]
                                                    ) * win_payoff;
    }

    // 计算失败时的payoff
    float losssum = 0;
    sui::CardSums card_losssum(sui::options.stack);

    j = oppo_combs.size() - 1;
    for(int i = player_combs.size() - 1;i >= 0;i --){
        const auto& one_player_comb = player_combs[i];
        while (j >= 0 && one_player_comb.rank > oppo_combs[j].rank){
            const auto& one_oppo_comb = oppo_combs[j];
            losssum += opponentReach[one_oppo_comb.reach_prob_index];

            card_losssum[one_oppo_comb.private_cards.card1] += opponentReach[one_oppo_comb.reach_prob_index];
            card_losssum[one_oppo_comb.private_cards.card2] += opponentReach[one_oppo_comb.reach_prob_index];
            j --;
        }
        payoffs[one_player_comb.reach_prob_index] += (losssum
                                                      - card_losssum[one_player_comb.private_cards.card1]
                                                      - card_losssum[one_player_comb.private_cards.card2]
                                                     ) * lose_payoff;
    }
    if(this->debug) {
        cout << ("[showdown]") << endl;
        node->printHistory();
        //System.out.println(Arrays.toString(payoffs));
    }
    return payoffs;
}

