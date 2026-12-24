#ifndef TEXASSOLVER_DIC5COMPAIRER_H
#define TEXASSOLVER_DIC5COMPAIRER_H
#include <cstdint>
#include <string>
#include <vector>

// Ranks hands from a text table of every five-card hand. Lower is stronger.
class Dic5Compairer {
public:
    // Reads the table for "holdem" or "shortdeck".
    Dic5Compairer(const std::string& resources, const std::string& mode);
    // The best five-card rank among 5 to 7 cards, given as a card mask.
    int rank(uint64_t cards) const;
    // Checks the loaded table against an independent reading of its source.
    static void validate(const std::string& resources, const std::string& mode);

private:
    std::vector<uint16_t> ranks; // by combinatorial index, UINT16_MAX when absent
};

#endif //TEXASSOLVER_DIC5COMPAIRER_H
