#pragma once
// Written for Sui: length- and checksum-framed arrays in solver checkpoints.
#include <cstdint>
#include <iostream>
#include <stdexcept>
namespace sui {
inline uint64_t checksum(const void *data, size_t bytes) {
  const auto *p = static_cast<const unsigned char *>(data);
  uint64_t h = 14695981039346656037ULL;
  for (size_t i = 0; i < bytes; ++i) {
    h ^= p[i];
    h *= 1099511628211ULL;
  }
  return h;
}
template <class T>
void saveBuffer(std::ostream &out, const T *data, size_t count) {
  uint64_t bytes = count * sizeof(T), hash = checksum(data, bytes);
  out.write(reinterpret_cast<const char *>(&bytes), 8);
  out.write(reinterpret_cast<const char *>(&hash), 8);
  out.write(reinterpret_cast<const char *>(data), bytes);
  if (!out)
    throw std::runtime_error("Checkpoint write failed");
}
template <class T> void loadBuffer(std::istream &in, T *data, size_t count) {
  uint64_t bytes = 0, hash = 0;
  in.read(reinterpret_cast<char *>(&bytes), 8);
  in.read(reinterpret_cast<char *>(&hash), 8);
  if (!in || bytes != count * sizeof(T))
    throw std::runtime_error("Checkpoint buffer shape mismatch");
  in.read(reinterpret_cast<char *>(data), bytes);
  if (!in || checksum(data, bytes) != hash)
    throw std::runtime_error("Corrupt checkpoint payload");
}
} // namespace sui
