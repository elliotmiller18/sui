#include "Card.h"
#include <cstdlib>
#include <set>
#include <sstream>
#include <stdexcept>

using namespace std;

namespace {
const string ranks = "23456789TJQKA", suits = "cdhs";
}

int parseCard(const string& text) {
    const auto rank = text.size() == 2 ? ranks.find(text[0]) : string::npos;
    const auto suit = text.size() == 2 ? suits.find(text[1]) : string::npos;
    if (rank == string::npos || suit == string::npos) throw runtime_error("Invalid card: " + text);
    return rank * 4 + suit;
}

string cardName(int card) { return {ranks[card / 4], suits[card % 4]}; }

vector<string> split(const string& text, char separator) {
    vector<string> parts;
    stringstream input(text);
    for (string part; getline(input, part, separator);) parts.push_back(part);
    return parts;
}

string PrivateCards::toString() const {
    return card1 > card2 ? cardName(card1) + cardName(card2) : cardName(card2) + cardName(card1);
}

vector<PrivateCards> parseRange(const string& text, uint64_t board) {
    vector<PrivateCards> range;
    set<uint64_t> seen;
    for (const auto& token : split(text, ',')) {
        const auto fields = split(token, ':');
        if (fields.empty() || fields.size() > 2) throw runtime_error("Invalid range entry: " + token);
        const string& hand = fields[0];
        const float weight = fields.size() == 2 ? atof(fields[1].c_str()) : 1;
        if (!(weight > 0)) continue;
        auto add = [&](int card1, int card2) {
            const PrivateCards cards{card1, card2, weight};
            if (cards.mask() & board) return;
            if (card1 == card2 || !seen.insert(cards.mask()).second)
                throw runtime_error("Repeated card or hand in range: " + token);
            range.push_back(cards);
        };
        if (hand.size() == 4) {
            add(parseCard(hand.substr(0, 2)), parseCard(hand.substr(2)));
            continue;
        }
        const char kind = hand.size() == 3 ? hand[2] : ' ';
        const bool pair = hand.size() > 1 && hand[0] == hand[1];
        if (hand.size() < 2 || hand.size() > 3 || (kind != ' ' && kind != 's' && kind != 'o') || (pair && kind == 's'))
            throw runtime_error("Invalid hand in range: " + token);
        for (int i = 0; i < 4; ++i)
            for (int j = pair ? i + 1 : 0; j < 4; ++j)
                if (kind == ' ' || (kind == 's') == (i == j))
                    add(parseCard({hand[0], suits[i]}), parseCard({hand[1], suits[j]}));
    }
    return range;
}
