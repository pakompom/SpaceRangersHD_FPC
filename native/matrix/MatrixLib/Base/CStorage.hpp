// MatrixGame - SR2 Planetary battles engine
// Licensed under GPLv2 or any later version; see LICENSE.
#pragma once
#include "CBuf.hpp"
#include "CBlockPar.hpp"
#include "CMain.hpp"
#include <cstddef>
#include <memory>
#include <span>
#include <vector>

namespace Base {
enum EStorageType : std::uint32_t {
    ST_INT32, ST_DWORD, ST_BYTE, ST_FLOAT, ST_DOUBLE, ST_WCHAR,
    ST_COMPRESSED = 0x80000000u
};
inline int StorageTypeSize(EStorageType t) {
    if (t > ST_WCHAR) ERROR_S(L"Unknown storage element type");
    return t == ST_DOUBLE ? 8 : t == ST_BYTE ? 1 : t == ST_WCHAR ? 2 : 4;
}

// Runtime arrays own aligned storage. Packed file headers are decoded separately.
class CDataBuf {
    struct Array { std::vector<std::max_align_t> data; std::uint32_t count = 0; };
    std::uint32_t elementSize_;
    std::vector<Array> arrays_;
    void resize(std::uint32_t index, std::uint32_t count);
    template <class D> void type() const {
        static_assert(std::is_trivially_copyable_v<D> && alignof(D) <= alignof(std::max_align_t));
        if (sizeof(D) != elementSize_) ERROR_S(L"Storage element type mismatch");
    }
public:
    CDataBuf(CHeap*, EStorageType type) : elementSize_(StorageTypeSize(type)) {}
    template <class D> D* GetFirst(int i) {
        type<D>(); return reinterpret_cast<D*>(arrays_.at(i).data.data());
    }
    template <class D> D* GetEnd(int i) {
        auto* first = GetFirst<D>(i);
        return arrays_.at(i).count ? first + arrays_.at(i).count : first;
    }
    template <class D> void SetArrayLength(std::uint32_t i, int count) {
        type<D>(); if (count < 0) ERROR_E; resize(i, static_cast<std::uint32_t>(count));
    }
    template <class D> void SetArray(std::uint32_t i, const D* data, int count) {
        type<D>(); if (count < 0 || (!data && count)) ERROR_E;
        // The source may belong to this same array and be invalidated by resize.
        std::vector<std::uint8_t> copy(static_cast<std::size_t>(count) * sizeof(D));
        if (!copy.empty()) memcpy(copy.data(), data, copy.size());
        resize(i, static_cast<std::uint32_t>(count));
        if (!copy.empty()) memcpy(arrays_.at(i).data.data(), copy.data(), copy.size());
    }
    template <class D> void AddToArray(std::uint32_t i, const D* data, int count) {
        type<D>(); if (count < 0 || (!data && count)) ERROR_E;
        const auto old = arrays_.at(i).count;
        if (std::uint64_t(old) + count > UINT32_MAX) ERROR_E;
        std::vector<std::uint8_t> copy(static_cast<std::size_t>(count) * sizeof(D));
        if (!copy.empty()) memcpy(copy.data(), data, copy.size());
        resize(i, old + static_cast<std::uint32_t>(count));
        if (!copy.empty()) memcpy(reinterpret_cast<std::uint8_t*>(arrays_.at(i).data.data()) + old * sizeof(D), copy.data(), copy.size());
    }
    template <class D> void AddToArray(std::uint32_t i, D value) { AddToArray(i, &value, 1); }
    int AddArray();
    std::uint32_t GetArrayLength(int i) const { return arrays_.at(i).count; }
    std::uint32_t GetArraysCount() const { return static_cast<std::uint32_t>(arrays_.size()); }
    void SetWStr(std::uint32_t i, const std::wstring& str);
    int AddWStr(const std::wstring& str);
    std::wstring GetAsWStr(int i);
    ParamParser GetAsParamParser(int i) { return GetAsWStr(i); }
    int FindAsWStr(const wchar* str, int len);
    int FindAsWStr(const std::wstring& str) { return FindAsWStr(str.data(), static_cast<int>(str.size())); }
    int FindAsWStr(const wchar* str) { return FindAsWStr(std::wstring(str)); }
    CBuf Encode() const;
    void Decode(std::span<const std::uint8_t> bytes);
};

class CStorageRecordItem : public CMain {
    std::wstring name_;
    EStorageType type_ = ST_BYTE;
    std::unique_ptr<CDataBuf> buffer_;
public:
    CStorageRecordItem(const CStorageRecordItem& item);
    CStorageRecordItem(const std::wstring& name, EStorageType type);
    explicit CStorageRecordItem(CHeap*) : CStorageRecordItem(L"", ST_BYTE) {}
    void InitBuf(CHeap* heap) { buffer_ = std::make_unique<CDataBuf>(heap, type_); }
    void ReleaseBuf(CHeap*) { buffer_.reset(); }
    const std::wstring& GetName() const { return name_; }
    CDataBuf* GetBuf(EStorageType st) { return st == type_ ? buffer_.get() : nullptr; }
    std::uint32_t CalcUniqID(std::uint32_t seed);
    void Save(CBuf& buf, bool compression);
    bool Load(CBuf& buf);
};

class CStorageRecord : public CMain {
    std::wstring name_;
    std::vector<std::unique_ptr<CStorageRecordItem>> items_;
public:
    CStorageRecord(const CStorageRecord& rec);
    explicit CStorageRecord(std::wstring name, CHeap* = nullptr) : name_(std::move(name)) {}
    explicit CStorageRecord(CHeap*) {}
    const std::wstring& GetName() const { return name_; }
    void AddItem(const CStorageRecordItem& item);
    CDataBuf* GetBuf(const wchar* column, EStorageType st);
    std::uint32_t CalcUniqID(std::uint32_t seed);
    void Save(CBuf& buf, bool compression);
    bool Load(CBuf& buf);
};

class CStorage : public CMain {
    CHeap* m_Heap;
    std::vector<std::unique_ptr<CStorageRecord>> records_;
public:
    explicit CStorage(CHeap* heap = nullptr) : m_Heap(heap) {}
    void Clear() { records_.clear(); }
    void AddRecord(const CStorageRecord& record);
    void DelRecord(const wchar* table);
    CDataBuf* GetBuf(const wchar* table, const wchar* column, EStorageType st);
    bool IsTablePresent(const wchar* table);
    std::uint32_t CalcUniqID();
    void Save(const wchar* filename, bool compression = false);
    bool Load(const wchar* filename);
    void Save(CBuf& buf, bool compression = false);
    bool Load(CBuf& buf);
    void StoreBlockPar(const wchar* root, const CBlockPar& bp);
    void RestoreBlockPar(const wchar* root, CBlockPar& bp);
};
}
