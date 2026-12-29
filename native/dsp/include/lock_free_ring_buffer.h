#pragma once

#include <atomic>
#include <cstddef>
#include <cstring>
#include <vector>

namespace desibeats {

/// Wait-free single-producer / single-consumer (SPSC) ring buffer for
/// interleaved 32-bit float PCM frames. Zero locks, zero allocations after init.
class LockFreePcmRingBuffer {
 public:
  explicit LockFreePcmRingBuffer(size_t capacityFloats = 0) {
    if (capacityFloats > 0) {
      resize(capacityFloats);
    }
  }

  void resize(size_t capacityFloats) {
    // Power of 2 capacity for fast bitwise wraparound
    size_t pow2 = 1;
    while (pow2 < capacityFloats) pow2 <<= 1;
    buffer_.assign(pow2, 0.0f);
    mask_ = pow2 - 1;
    readPos_.store(0, std::memory_order_relaxed);
    writePos_.store(0, std::memory_order_relaxed);
  }

  void clear() noexcept {
    readPos_.store(0, std::memory_order_relaxed);
    writePos_.store(0, std::memory_order_relaxed);
  }

  size_t capacity() const noexcept { return buffer_.size(); }

  size_t availableRead() const noexcept {
    const size_t w = writePos_.load(std::memory_order_acquire);
    const size_t r = readPos_.load(std::memory_order_relaxed);
    return w - r;
  }

  size_t availableWrite() const noexcept {
    return buffer_.size() - availableRead();
  }

  size_t write(const float* src, size_t count) noexcept {
    if (buffer_.empty() || count == 0) return 0;
    const size_t w = writePos_.load(std::memory_order_relaxed);
    const size_t r = readPos_.load(std::memory_order_acquire);
    const size_t avail = buffer_.size() - (w - r);
    const size_t toWrite = count < avail ? count : avail;
    if (toWrite == 0) return 0;

    for (size_t i = 0; i < toWrite; ++i) {
      buffer_[(w + i) & mask_] = src[i];
    }
    writePos_.store(w + toWrite, std::memory_order_release);
    return toWrite;
  }

  size_t read(float* dst, size_t count) noexcept {
    if (buffer_.empty() || count == 0) return 0;
    const size_t r = readPos_.load(std::memory_order_relaxed);
    const size_t w = writePos_.load(std::memory_order_acquire);
    const size_t avail = w - r;
    const size_t toRead = count < avail ? count : avail;
    if (toRead == 0) return 0;

    for (size_t i = 0; i < toRead; ++i) {
      dst[i] = buffer_[(r + i) & mask_];
    }
    readPos_.store(r + toRead, std::memory_order_release);
    return toRead;
  }

 private:
  std::vector<float> buffer_;
  size_t mask_{0};
  alignas(64) std::atomic<size_t> readPos_{0};
  alignas(64) std::atomic<size_t> writePos_{0};
};

/// Triple-buffered lock-free snapshot mailbox for DSP parameters or telemetry.
/// Writer writes into inactive slot and publishes atomically; reader acquires latest.
template <typename T>
class LockFreeSnapshotBox {
 public:
  LockFreeSnapshotBox() {
    for (auto& slot : slots_) {
      std::memset(&slot, 0, sizeof(T));
    }
  }

  void write(const T& value) noexcept {
    const uint32_t current = publishedIndex_.load(std::memory_order_relaxed);
    const uint32_t reading = activeReaderIndex_.load(std::memory_order_acquire);
    uint32_t next = 0;
    while (next == current || next == reading) {
      next = (next + 1) % 3;
    }
    slots_[next] = value;
    publishedIndex_.store(next, std::memory_order_release);
    sequence_.fetch_add(1, std::memory_order_release);
  }

  bool readIfUpdated(T& out, uint64_t& lastSequence) noexcept {
    const uint64_t seq = sequence_.load(std::memory_order_acquire);
    if (seq == lastSequence) return false;
    const uint32_t idx = publishedIndex_.load(std::memory_order_acquire);
    activeReaderIndex_.store(idx, std::memory_order_release);
    out = slots_[idx];
    lastSequence = seq;
    return true;
  }

  void readLatest(T& out) noexcept {
    const uint32_t idx = publishedIndex_.load(std::memory_order_acquire);
    activeReaderIndex_.store(idx, std::memory_order_release);
    out = slots_[idx];
  }

 private:
  T slots_[3]{};
  alignas(64) std::atomic<uint32_t> publishedIndex_{0};
  alignas(64) std::atomic<uint32_t> activeReaderIndex_{0};
  alignas(64) std::atomic<uint64_t> sequence_{0};
};

}  // namespace desibeats
