#include "compairer/Dic5Compairer.h"
#include "Card.h"

#include <algorithm>
#include <array>
#include <charconv>
#include <climits>
#include <cstring>
#include <fstream>
#include <iostream>
#include <random>
#include <stdexcept>

using std::runtime_error;

namespace {
constexpr size_t fiveCardHands = 2598960; // 52 choose 5

std::string tablePath(const std::string& resources, const std::string& mode) {
    return resources + "/compairer/card5_dic_sorted" + (mode == "shortdeck" ? "_shortdeck" : "") + ".txt";
}

struct ChooseTable {
    size_t c[53][6]{};
    ChooseTable() {
        for (int n = 0; n <= 52; ++n) {
            c[n][0] = 1;
            for (int k = 1; n && k <= 5; ++k) c[n][k] = c[n - 1][k] + c[n - 1][k - 1];
        }
    }
};
const ChooseTable choose;

size_t fiveCardIndex(uint64_t mask) {
    size_t index = 0;
    for (int k = 1; mask; mask &= mask - 1) index += choose.c[__builtin_ctzll(mask)][k++];
    return index;
}
} // namespace

Dic5Compairer::Dic5Compairer(const std::string& resources, const std::string& mode) : ranks(fiveCardHands, UINT16_MAX) {
    std::ifstream input(tablePath(resources, mode));
    if (!input) throw runtime_error("Cannot open evaluator dictionary");
    std::array<int8_t, 256 * 256> ids;
    ids.fill(-1);
    for (int card = 0; card < 52; ++card) {
        const auto text = cardName(card);
        ids[text[0] * 256 + text[1]] = card;
    }
    // Rows look like "2c-2d-2h-2s-3c,166". Loading dominates short solves, so
    // decode them in place from a fixed buffer.
    std::vector<char> buffer(128 * 1024);
    size_t kept = 0, count = 0;
    do {
        input.read(buffer.data() + kept, buffer.size() - kept);
        const auto size = kept + input.gcount();
        size_t start = 0;
        while (start < size) {
            const char* line = buffer.data() + start;
            auto end = static_cast<const char*>(memchr(line, '\n', size - start));
            if (!end && !input.eof()) break;
            if (!end) end = buffer.data() + size;
            start = end - buffer.data() + (end != buffer.data() + size);
            if (end > line && end[-1] == '\r') --end;
            if (end - line < 16 || line[14] != ',') throw runtime_error("Malformed evaluator dictionary row");
            uint64_t mask = 0;
            for (int i = 0; i < 15; i += 3) {
                const int card = ids[uint8_t(line[i]) * 256 + uint8_t(line[i + 1])];
                if (card < 0 || (i && line[i - 1] != '-')) throw runtime_error("Invalid evaluator card");
                mask |= uint64_t(1) << card;
            }
            uint16_t rank;
            const auto parsed = std::from_chars(line + 15, end, rank);
            if (parsed.ec != std::errc{} || parsed.ptr != end || rank == UINT16_MAX || __builtin_popcountll(mask) != 5)
                throw runtime_error("Invalid evaluator dictionary hand or rank");
            auto& slot = ranks[fiveCardIndex(mask)];
            if (slot != UINT16_MAX) throw runtime_error("Repeated dictionary hand");
            slot = rank;
            ++count;
        }
        kept = size - start;
        if (kept == buffer.size() || input.bad() || (input.fail() && !input.eof()))
            throw runtime_error("Invalid evaluator dictionary stream");
        memmove(buffer.data(), buffer.data() + start, kept);
    } while (!input.eof());
    if (count != (mode == "shortdeck" ? 376992 : fiveCardHands))
        throw runtime_error("Incomplete evaluator dictionary");
}

int Dic5Compairer::rank(uint64_t mask) const {
    int cards[7], n = 0;
    for (; mask; mask &= mask - 1) {
        if (n == 7) throw runtime_error("Too many evaluator cards");
        cards[n++] = __builtin_ctzll(mask);
    }
    if (n < 5) throw runtime_error("Too few evaluator cards");
    int best = INT_MAX;
    for (int a = 0; a < n - 4; ++a)
        for (int b = a + 1; b < n - 3; ++b)
            for (int c = b + 1; c < n - 2; ++c)
                for (int d = c + 1; d < n - 1; ++d)
                    for (int e = d + 1; e < n; ++e) {
                        const auto rank = ranks[choose.c[cards[a]][1] + choose.c[cards[b]][2] + choose.c[cards[c]][3] +
                                                choose.c[cards[d]][4] + choose.c[cards[e]][5]];
                        if (rank == UINT16_MAX) throw runtime_error("Evaluator hand missing from dictionary");
                        best = std::min(best, int(rank));
                    }
    return best;
}

void Dic5Compairer::validate(const std::string& resources, const std::string& mode) {
    const Dic5Compairer table(resources, mode);
    std::ifstream source(tablePath(resources, mode));
    std::string row;
    size_t five = 0;
    while (std::getline(source, row)) {
        const auto fields = split(row, ',');
        uint64_t mask = 0;
        for (const auto& card : split(fields.at(0), '-')) mask |= uint64_t(1) << parseCard(card);
        if (table.rank(mask) != stoi(fields.at(1)))
            throw runtime_error("Five-card evaluator mismatch");
        ++five;
    }
    // Seven-card ranks are the best of 21 five-card hands, now known to be right.
    std::vector<int> cards;
    for (int card = mode == "shortdeck" ? 16 : 0; card < 52; ++card) cards.push_back(card);
    std::mt19937 generator(1);
    constexpr int trials = 10000;
    for (int trial = 0; trial < trials; ++trial) {
        std::shuffle(cards.begin(), cards.end(), generator);
        uint64_t mask = 0;
        for (int k = 0; k < 7; ++k) mask |= uint64_t(1) << cards[k];
        int best = INT_MAX;
        for (int x = 0; x < 7; ++x)
            for (int y = x + 1; y < 7; ++y)
                best = std::min(best, table.rank(mask & ~(uint64_t(1) << cards[x]) & ~(uint64_t(1) << cards[y])));
        if (table.rank(mask) != best) throw runtime_error("Seven-card evaluator mismatch");
    }
    std::cout << "SUI_EVALUATOR_VALIDATED: five=" << five << " seven=" << trials << std::endl;
}
