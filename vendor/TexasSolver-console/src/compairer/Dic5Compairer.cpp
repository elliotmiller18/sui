#include "tools/SuiOptions.h"
//
// Created by Xuefeng Huang on 2020/1/29.
//

#include "compairer/Dic5Compairer.h"

#include <array>
#include <charconv>
#include <climits>
#include <cstring>
#include <numeric>
#include <random>
#include <utility>

Dic5Compairer::Dic5Compairer(string dic_dir, int lines)
    : Compairer(std::move(dic_dir), lines) {
  // Written for Sui: decode each dictionary row once for either lookup layout.
  ifstream input(this->dic_dir);
  if (!input)
    throw runtime_error("Cannot open evaluator dictionary");

  const size_t expected = lines - 1;
  if (sui::options.dense)
    denseRanks.assign(2598960, UINT16_MAX);
  else
    cardslong2rank.reserve(expected);

  // Written for Sui. Decode fixed-width tokens directly from a bounded
  // stream buffer. Preserve the same dense index and duplicate checks.
  if (sui::options.dense && sui::options.bulkRanks) {
    std::array<int8_t, 256 * 256> ids;
    ids.fill(-1);
    for (int card = 0; card < 52; ++card) {
      auto text = Card::intCard2Str(card);
      ids[text[0] * 256 + text[1]] = card;
    }
    vector<char> buffer(128 * 1024);
    size_t offset = 0, count = 0;
    do {
      input.read(buffer.data() + offset, buffer.size() - offset);
      const auto size = offset + input.gcount();
      size_t start = 0;
      while (start < size) {
        auto line = buffer.data() + start;
        const char *end =
            static_cast<const char *>(memchr(line, '\n', size - start));
        if (!end && !input.eof())
          break;
        if (!end)
          end = buffer.data() + size;
        start = end - buffer.data() + (end != buffer.data() + size);
        if (end > line && end[-1] == '\r')
          --end;
        if (end - line < 16 || line[14] != ',')
          throw runtime_error("Malformed evaluator dictionary row");
        uint64_t mask = 0;
        for (int i = 0; i < 15; i += 3) {
          int card = ids[uint8_t(line[i]) * 256 + uint8_t(line[i + 1])];
          if (card < 0 || (i && line[i - 1] != '-'))
            throw runtime_error("Invalid evaluator card");
          mask |= uint64_t(1) << card;
        }
        uint16_t rank;
        auto parsed = std::from_chars(line + 15, end, rank);
        if (parsed.ec != std::errc{} || parsed.ptr != end ||
            rank == UINT16_MAX || __builtin_popcountll(mask) != 5)
          throw runtime_error("Invalid evaluator dictionary hand or rank");
        auto &slot = denseRanks[denseIndex(mask)];
        if (slot != UINT16_MAX)
          throw runtime_error("Repeated dictionary hand");
        slot = rank;
        ++count;
      }
      offset = size - start;
      if (offset == buffer.size() || input.bad() ||
          (input.fail() && !input.eof()))
        throw runtime_error("Invalid evaluator dictionary stream");
      if (offset)
        memmove(buffer.data(), buffer.data() + start, offset);
    } while (!input.eof());
    if (count != expected)
      throw runtime_error("Incomplete evaluator dictionary");
    return;
  }

  string line;
  progressbar bar(lines / 1000);
  size_t count = 0;
  while (getline(input, line)) {
    // Five two-character cards separated by hyphens, followed by ",rank".
    if (line.size() < 16 || line[14] != ',')
      throw runtime_error("Malformed evaluator dictionary row");
    uint64_t mask = 0;
    for (size_t offset = 0; offset < 14; offset += 3) {
      if (offset > 0 && line[offset - 1] != '-')
        throw runtime_error("Malformed dictionary card separator");
      const int card = Card::strCard2int(line.substr(offset, 2));
      mask |= uint64_t(1) << card;
    }
    const int rank = stoi(line.substr(15));
    if (__builtin_popcountll(mask) != 5 || rank < 0 || rank >= UINT16_MAX)
      throw runtime_error("Invalid evaluator dictionary hand or rank");

    if (sui::options.dense) {
      auto& slot = denseRanks.at(denseIndex(mask));
      if (slot != UINT16_MAX)
        throw runtime_error("Repeated dictionary hand");
      slot = static_cast<uint16_t>(rank);
    } else if (!cardslong2rank.emplace(mask, rank).second) {
      throw runtime_error("Repeated dictionary hand");
    }
    ++count;
    if (!sui::options.dense && count % 1000 == 0)
      bar.update();
  }
  if (!sui::options.dense)
    cout << endl;
  if (count != expected)
    throw runtime_error("Incomplete evaluator dictionary");
}

Compairer::CompairResult Dic5Compairer::compairRanks(int rank_former, int rank_latter) {
    if (rank_former < rank_latter) {
        // rank更小的牌更大，0是同花顺
        return CompairResult::LARGER;
    } else if (rank_former > rank_latter) {
        return CompairResult::SMALLER;
    } else {
        // rank_former == rank_latter
        return CompairResult::EQUAL;
    }
}

Compairer::CompairResult
Dic5Compairer::compair(vector<Card> private_former, vector<Card> private_latter, vector<Card> public_board) {
    if(private_former.size() != 2)
        throw runtime_error(
                fmt::format("private former size incorrect,excepted 2, actually {}",private_former.size())
                );
    if(private_latter.size() != 2)
        throw runtime_error(
                fmt::format("private latter size incorrect,excepted 2, actually {}",private_latter.size())
        );
    if(public_board.size() != 5)
        throw runtime_error(
                fmt::format("public board size incorrect,excepted 2, actually {}",public_board.size())
        );

    vector<Card> former_cards(private_former);
    former_cards.insert(former_cards.end(),public_board.begin(),public_board.end());
    int rank_former = this->getRank(former_cards);

    vector<Card> latter_cards(private_latter);
    latter_cards.insert(latter_cards.end(),public_board.begin(),public_board.end());
    int rank_latter = this->getRank(latter_cards);

    return this->compairRanks(rank_former,rank_latter);
}

Compairer::CompairResult
Dic5Compairer::compair(vector<int> private_former, vector<int> private_latter, vector<int> public_board) {
    if(private_former.size() != 2)
        throw runtime_error(
                fmt::format("private former size incorrect,excepted 2, actually {}",private_former.size())
        );
    if(private_latter.size() != 2)
        throw runtime_error(
                fmt::format("private latter size incorrect,excepted 2, actually {}",private_latter.size())
        );
    if(public_board.size() != 5)
        throw runtime_error(
                fmt::format("public board size incorrect,excepted 2, actually {}",public_board.size())
        );

    vector<int> former_cards(private_former);
    former_cards.insert(former_cards.end(),public_board.begin(),public_board.end());
    int rank_former = this->getRank(former_cards);

    vector<int> latter_cards(private_latter);
    latter_cards.insert(latter_cards.end(),public_board.begin(),public_board.end());
    int rank_latter = this->getRank(latter_cards);

    return this->compairRanks(rank_former,rank_latter);
}

int Dic5Compairer::getRank(vector<Card> cards) {
    vector<int> cards_int(cards.size());
    for(int i = 0;i < cards.size();i++){
        cards_int[i] = cards[i].getCardInt();
    }
    return this->getRank(cards_int);
}

int Dic5Compairer::getRank(vector<int> cards) {
    if(sui::options.dense) return denseRank(Card::boardInts2long(cards));
    Combinations<int> comb_cards(std::move(cards),5);
    int min_rank = numeric_limits<int>::max();
    for (const vector<int>& one_comb : comb_cards)
    {
        if(one_comb.size() != 5)throw runtime_error(fmt::format("card size incorrect: {} should be 5",one_comb.size()));
        uint64_t comb_uint64 = Card::boardInts2long(one_comb);
        int rank = this->cardslong2rank[comb_uint64];
        min_rank = min(rank,min_rank);
    }
    return min_rank;
}

int Dic5Compairer::get_rank(vector<Card> private_hand, vector<Card> public_board) {
    vector<Card> concatenate_vec(private_hand);
    concatenate_vec.insert(concatenate_vec.end(),public_board.begin(),public_board.end());
    return this->getRank(concatenate_vec);
}

int Dic5Compairer::get_rank(vector<int> private_hand, vector<int> public_board) {
    vector<int> concatenate_vec(private_hand);
    concatenate_vec.insert(concatenate_vec.end(),public_board.begin(),public_board.end());
    return this->getRank(concatenate_vec);
}

int Dic5Compairer::get_rank(uint64_t private_hand, uint64_t public_board) {
    if(sui::options.dense) return denseRank(private_hand|public_board);
    return this->get_rank(Card::long2board(private_hand),Card::long2board(public_board));
}

namespace {
struct ChooseTable {
  size_t c[53][6]{};
  ChooseTable() {
    for (int n = 0; n <= 52; ++n) {
      c[n][0] = 1;
      for (int k = 1; k <= 5; ++k)
        if (n)
          c[n][k] = c[n - 1][k] + c[n - 1][k - 1];
    }
  }
};
const ChooseTable choose;
} // namespace
size_t Dic5Compairer::denseIndex(uint64_t mask) {
  size_t index = 0;
  int k = 1;
  while (mask) {
    int card = __builtin_ctzll(mask);
    index += choose.c[card][k++];
    mask &= mask - 1;
  }
  return index;
}
int Dic5Compairer::denseRank(uint64_t mask) const {
  int cards[7], n = 0;
  while (mask) {
    if (n == 7)
      throw runtime_error("Too many evaluator cards");
    cards[n++] = __builtin_ctzll(mask);
    mask &= mask - 1;
  }
  if (n < 5)
    throw runtime_error("Too few evaluator cards");
  int best = INT_MAX;
  for (int a = 0; a < n - 4; ++a)
    for (int b = a + 1; b < n - 3; ++b)
      for (int c = b + 1; c < n - 2; ++c)
        for (int d = c + 1; d < n - 1; ++d)
          for (int e = d + 1; e < n; ++e) {
            size_t index = choose.c[cards[a]][1] + choose.c[cards[b]][2] +
                           choose.c[cards[c]][3] + choose.c[cards[d]][4] +
                           choose.c[cards[e]][5];
            auto rank = denseRanks[index];
            if (rank == UINT16_MAX)
              throw runtime_error("Evaluator hand missing from dictionary");
            best = min(best, int(rank));
          }
  return best;
}

void Dic5Compairer::validateDictionary(const string &path, int lines) {
  auto saved = sui::options;
  sui::options.dense = false;
  Dic5Compairer old(path, lines);
  sui::options.dense = true;
  Dic5Compairer packed(path, lines);
  // Independently decode the source for validation: both tables share a loader.
  ifstream reference(path);
  if (!reference)
    throw runtime_error("Cannot open reference dictionary");
  string row;
  size_t checked = 0;
  while (getline(reference, row)) {
    const auto fields = string_split(row, ',');
    if (fields.size() != 2)
      throw runtime_error("Invalid reference dictionary row");
    const auto mask = Card::boardCards2long(string_split(fields[0], '-'));
    const int expected = stoi(fields[1]);
    if (old.cardslong2rank.at(mask) != expected || packed.denseRank(mask) != expected)
      throw runtime_error("Five-card evaluator mismatch");
    ++checked;
  }
  if (checked != old.cardslong2rank.size())
    throw runtime_error("Incomplete reference dictionary");
  vector<int> cards;
  for (int i = (lines == 376993 ? 16 : 0); i < 52; ++i)
    cards.push_back(i);
  std::mt19937 generator(20261111);
  for (int trial = 0; trial < 10000; ++trial) {
    std::shuffle(cards.begin(), cards.end(), generator);
    uint64_t mask = 0;
    for (int k = 0; k < 7; ++k)
      mask |= uint64_t(1) << cards[k];
    int rank = INT_MAX;
    for (int a = 0; a < 3; ++a)
      for (int b = a + 1; b < 4; ++b)
        for (int c = b + 1; c < 5; ++c)
          for (int d = c + 1; d < 6; ++d)
            for (int e = d + 1; e < 7; ++e) {
              auto key = (uint64_t(1) << cards[a]) | (uint64_t(1) << cards[b]) |
                         (uint64_t(1) << cards[c]) | (uint64_t(1) << cards[d]) |
                         (uint64_t(1) << cards[e]);
              rank = min(rank, old.cardslong2rank.at(key));
            }
    if (packed.denseRank(mask) != rank)
      throw runtime_error("Seven-card evaluator mismatch");
  }
  sui::options = saved;
  cout << "SUI_EVALUATOR_VALIDATED: five=" << old.cardslong2rank.size()
       << " seven=10000" << endl;
}
