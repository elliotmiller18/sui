#include "tools/SuiOptions.h"
//
// Created by Xuefeng Huang on 2020/1/30.
//

#include "nodes/ActionNode.h"

#include <utility>
#include <trainable/DiscountedCfrTrainable.h>

ActionNode::ActionNode(vector<GameActions> actions, vector<shared_ptr<GameTreeNode>> childrens, int player,
                       GameTreeNode::GameRound round, double pot, shared_ptr<GameTreeNode> parent) :GameTreeNode(round,pot,std::move(parent)){
    this->actions = std::move(actions);
    this->player = player;
    this->childrens = std::move(childrens);

}

vector<GameActions>& ActionNode::getActions() {
    return this->actions;
}

vector<shared_ptr<GameTreeNode>>& ActionNode::getChildrens() {
    return this->childrens;
}

int ActionNode::getPlayer() {
    return this->player;
}

GameTreeNode::GameTreeNodeType ActionNode::getType() {
    return ACTION;
}

shared_ptr<Trainable> ActionNode::getTrainable(int i,bool create_on_site) {
    if(packed){auto*p=packed->get(i,create_on_site);return p?shared_ptr<Trainable>(packed,p):nullptr;}
    if(i < 0 || i >= this->trainables.size()){
        throw runtime_error(fmt::format("size unacceptable {} > {} ",i,this->trainables.size()));
    }
    if(this->trainables[i] == nullptr && create_on_site){
        this->trainables[i] = make_shared<DiscountedCfrTrainable>(player_privates,*this);
    }
    return this->trainables[i];
}

void ActionNode::setTrainable(vector<shared_ptr<Trainable>> trainables,vector<PrivateCards>* player_privates) {
    this->trainables = trainables;
    this->player_privates = player_privates;
}

void ActionNode::setActions(const vector<GameActions> &actions) {
    ActionNode::actions = actions;
}

void ActionNode::setChildrens(const vector<shared_ptr<GameTreeNode>> &childrens) {
    ActionNode::childrens = childrens;
}

void ActionNode::setPacked(shared_ptr<DealLayout> layout,vector<PrivateCards>* range,bool compactRiver){player_privates=range;packed=make_shared<PackedStore>(*this,*range,std::move(layout),compactRiver);}

Trainable* ActionNode::borrowTrainable(int i,bool create){
    // The caller holds the action node for the entire traversal frame. Its store
    // owns every returned state, so no per-visit shared control-block increment.
    if(packed)return packed->get(i,create);
    if(i<0||i>=trainables.size())throw runtime_error("Trainable index out of bounds");
    if(!trainables[i]&&create)trainables[i]=make_shared<DiscountedCfrTrainable>(player_privates,*this);
    return trainables[i].get();
}

void ActionNode::applyLocks(vector<float>& strategy) const {
    for (const auto& row : lockedHands)
        for (size_t a = 0; a < row.second.size(); ++a)
            strategy[a * player_privates->size() + row.first] = row.second[a];
}

json ActionNode::exportStrategy(Trainable& state) const {
    json result = state.dump_strategy(false);
    for (const auto& row : lockedHands)
        result["strategy"][player_privates->at(row.first).toString()] = row.second;
    return result;
}
