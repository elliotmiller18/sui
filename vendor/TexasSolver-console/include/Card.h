#ifndef TEXASSOLVER_CARD_H
#define TEXASSOLVER_CARD_H
#include <cstdint>
#include <string>
#include <vector>

// A card is a number: rank * 4 + suit, from 2c = 0 to As = 51.
int parseCard(const std::string& text);
std::string cardName(int card);
std::vector<std::string> split(const std::string& text, char separator);

struct PrivateCards {
    int card1, card2;
    float weight;
    uint64_t mask() const { return uint64_t(1) << card1 | uint64_t(1) << card2; }
    std::string toString() const; // higher card first
};

// Expands "AA,AKs:0.5,AK,AhQd:0.25", skipping zero weights and blocked hands.
std::vector<PrivateCards> parseRange(const std::string& text, uint64_t board);

#endif //TEXASSOLVER_CARD_H
