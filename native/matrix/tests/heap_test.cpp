#include "Test.hpp"
#include "CHeap.hpp"
#include <limits>

int main() {
    using Base::CHeap;
    // Exercise both the game-facing debug allocator and the release allocator.
    auto* bytes = static_cast<unsigned char*>(HAllocClear(17, nullptr));
    CHECK(reinterpret_cast<uintptr_t>(bytes) % alignof(std::max_align_t) == 0);
    for (int i = 0; i < 17; ++i) { CHECK(bytes[i] == 0); bytes[i] = i + 1; }
    bytes = static_cast<unsigned char*>(HReAllocClear(bytes, 4097, nullptr));
    for (int i = 0; i < 17; ++i) CHECK(bytes[i] == i + 1);
    for (int i = 17; i < 4097; ++i) CHECK(bytes[i] == 0);
    rejects<std::bad_alloc>([&] { HReAllocClear(bytes, std::numeric_limits<size_t>::max(), nullptr); });
    CHECK(bytes[16] == 17); // failure did not consume the old block
    bytes = static_cast<unsigned char*>(HReAllocClear(bytes, 5, nullptr));
    CHECK(bytes[4] == 5);
    CHECK(HAllocClearEx(bytes, 0, nullptr) == nullptr);
    HFree(nullptr, nullptr);

    void* raw = CHeap::Alloc(7); std::memset(raw, 0x7f, 7);
    raw = CHeap::ReAllocClear(raw, 1031);
    CHECK(reinterpret_cast<uintptr_t>(raw) % alignof(std::max_align_t) == 0);
    const auto* read = static_cast<unsigned char*>(raw);
    for (int i = 0; i < 7; ++i) CHECK(read[i] == 0x7f);
    for (int i = 7; i < 1031; ++i) CHECK(read[i] == 0);
    CHeap::Free(raw);
#ifdef MEM_SPY_ENABLE
    CHECK(Base::SMemHeader::first_mem_block == nullptr && Base::SMemHeader::fullsize == 0);
#endif
}
