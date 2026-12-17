// MatrixGame - SR2 Planetary battles engine
// Licensed under GPLv2 or any later version; see LICENSE.
#include "CStorage.hpp"
#include "CRC32.hpp"
#include <MatrixPlatform/Binary.hpp>
#include <zlib.h>
#include <unordered_set>

namespace Base {
namespace {
using Matrix::Binary::little;
constexpr std::size_t maxDecodedSize = 1024u * 1024u * 1024u;
void require(bool valid) { if (!valid) ERROR_S(L"Invalid storage data"); }
CBuf compress(std::span<const std::uint8_t> bytes) {
    CBuf out;
    out.Add<std::uint32_t>(0x33304c5a); // ZL03
    out.Add<std::uint32_t>(static_cast<std::uint32_t>((bytes.size() + 64999) / 65000));
    while (!bytes.empty()) {
        auto chunk = bytes.first(std::min<std::size_t>(65000, bytes.size()));
        uLongf length = compressBound(chunk.size());
        std::vector<std::uint8_t> encoded(length);
        require(compress2(encoded.data(), &length, chunk.data(), chunk.size(), Z_BEST_COMPRESSION) == Z_OK);
        out.Add<std::uint32_t>(static_cast<std::uint32_t>(length));
        out.Add(encoded.data(), length);
        bytes = bytes.subspan(chunk.size());
    }
    return out;
}
CBuf decompress(std::span<const std::uint8_t> bytes) {
    require(bytes.size() >= 8 && little<std::uint32_t>(bytes) == 0x33304c5a);
    const auto count = little<std::uint32_t>(bytes, 4);
    bytes = bytes.subspan(8);
    require(count <= bytes.size() / 4 && std::uint64_t(count) * 65000 <= maxDecodedSize);
    CBuf out;
    for (std::uint32_t i = 0; i < count; ++i) {
        const auto length = little<std::uint32_t>(bytes);
        bytes = bytes.subspan(4);
        require(length <= bytes.size());
        std::array<std::uint8_t, 65000> block;
        uLongf decoded = block.size();
        require(uncompress(block.data(), &decoded, bytes.data(), length) == Z_OK);
        out.Add(block.data(), decoded);
        bytes = bytes.subspan(length);
    }
    require(bytes.empty());
    out.Pointer(0);
    return out;
}
std::span<const std::uint8_t> view(const CBuf& b) { return {static_cast<const std::uint8_t*>(b.Get()), b.Len()}; }
std::uint32_t nameCrc(std::uint32_t seed, const std::wstring& name) {
    CBuf bytes; bytes.WStrNZ(name);
    return CalcCRC32_Buf(seed, bytes.Get(), static_cast<dword>(bytes.Len()));
}
}

void CDataBuf::resize(std::uint32_t index, std::uint32_t count) {
    require(std::uint64_t(count) * elementSize_ <= maxDecodedSize);
    auto& array = arrays_.at(index);
    array.data.resize((std::size_t(count) * elementSize_ + sizeof(std::max_align_t) - 1) / sizeof(std::max_align_t));
    array.count = count;
}
int CDataBuf::AddArray() {
    require(arrays_.size() < INT32_MAX);
    arrays_.emplace_back();
    return static_cast<int>(arrays_.size() - 1);
}
void CDataBuf::SetWStr(std::uint32_t i, const std::wstring& str) {
    const auto utf16 = Matrix::Text::toUtf16(str);
    SetArray<char16_t>(i, utf16.data(), static_cast<int>(utf16.size()));
}
int CDataBuf::AddWStr(const std::wstring& str) { int i = AddArray(); SetWStr(i, str); return i; }
std::wstring CDataBuf::GetAsWStr(int i) {
    if (!GetArrayLength(i)) return {};
    return Matrix::Text::fromUtf16(std::u16string_view(GetFirst<char16_t>(i), GetArrayLength(i)));
}
int CDataBuf::FindAsWStr(const wchar* str, int len) {
    require(len >= 0);
    const std::wstring text(str, static_cast<std::size_t>(len));
    for (std::uint32_t i = 0; i < GetArraysCount(); ++i) if (GetAsWStr(i) == text) return static_cast<int>(i);
    return -1;
}
CBuf CDataBuf::Encode() const {
    CBuf out;
    std::uint64_t table = 12;
    for (const auto& a : arrays_) table += std::uint64_t(a.count) * elementSize_;
    require(table + arrays_.size() * 12 <= maxDecodedSize);
    out.Add<std::uint32_t>(static_cast<std::uint32_t>(table));
    out.Add<std::uint32_t>(GetArraysCount());
    out.Add<std::uint32_t>(elementSize_);
    for (const auto& a : arrays_) {
        const auto* data = reinterpret_cast<const std::uint8_t*>(a.data.data());
        if constexpr (std::endian::native == std::endian::little) out.Add(data, std::size_t(a.count) * elementSize_);
        else for (std::uint32_t i = 0; i < a.count; ++i) for (std::uint32_t b = elementSize_; b > 0; --b)
            out.Add<std::uint8_t>(data[i * elementSize_ + b - 1]);
    }
    std::uint32_t offset = 12;
    for (const auto& a : arrays_) {
        out.Add<std::uint32_t>(offset); out.Add<std::uint32_t>(a.count); out.Add<std::uint32_t>(a.count);
        offset += a.count * elementSize_;
    }
    return out;
}
void CDataBuf::Decode(std::span<const std::uint8_t> bytes) {
    require(bytes.size() >= 12 && little<std::uint32_t>(bytes, 8) == elementSize_);
    const auto table = little<std::uint32_t>(bytes, 0), count = little<std::uint32_t>(bytes, 4);
    require(table >= 12 && table <= bytes.size() && std::uint64_t(count) * 12 <= bytes.size() - table);
    std::vector<Array> decoded;
    decoded.reserve(count);
    for (std::uint32_t i = 0; i < count; ++i) {
        const auto at = std::size_t(table) + std::size_t(i) * 12;
        const auto offset = little<std::uint32_t>(bytes, at), length = little<std::uint32_t>(bytes, at + 4);
        const auto allocated = little<std::uint32_t>(bytes, at + 8);
        const auto size = std::uint64_t(length) * elementSize_;
        require(length <= allocated && offset >= 12 && offset <= table && size <= table - offset);
        Array a;
        a.count = length;
        a.data.resize((static_cast<std::size_t>(size) + sizeof(std::max_align_t) - 1) / sizeof(std::max_align_t));
        auto* data = reinterpret_cast<std::uint8_t*>(a.data.data());
        if (size) memcpy(data, bytes.data() + offset, static_cast<std::size_t>(size));
        if constexpr (std::endian::native == std::endian::big)
            for (std::uint32_t n = 0; n < length; ++n) std::reverse(data + n * elementSize_, data + (n + 1) * elementSize_);
        decoded.push_back(std::move(a));
    }
    arrays_ = std::move(decoded);
}
CStorageRecordItem::CStorageRecordItem(const CStorageRecordItem& item)
    : name_(item.name_), type_(item.type_), buffer_(item.buffer_ ? std::make_unique<CDataBuf>(*item.buffer_) : nullptr) {}
CStorageRecordItem::CStorageRecordItem(const std::wstring& name, EStorageType type)
    : name_(name), type_(type), buffer_(std::make_unique<CDataBuf>(nullptr, type)) {}
std::uint32_t CStorageRecordItem::CalcUniqID(std::uint32_t seed) {
    auto bytes = buffer_->Encode();
    auto crc = CalcCRC32_Buf(nameCrc(seed, name_), bytes.Get(), static_cast<dword>(bytes.Len()));
    CBuf type; type.Add<std::uint32_t>(type_);
    return CalcCRC32_Buf(crc, type.Get(), 4);
}
void CStorageRecordItem::Save(CBuf& out, bool compression) {
    auto bytes = buffer_->Encode();
    if (compression) bytes = compress(view(bytes));
    out.WStr(name_);
    out.Add<std::uint32_t>(type_ | (compression ? std::uint32_t(ST_COMPRESSED) : 0u));
    out.Add<std::uint32_t>(static_cast<std::uint32_t>(bytes.Len()));
    out.Add(bytes.Get(), bytes.Len());
}
bool CStorageRecordItem::Load(CBuf& in) {
    name_ = in.WStr();
    auto type = in.Get<std::uint32_t>();
    auto size = in.Get<std::uint32_t>();
    require(size <= in.Len() - in.Pointer());
    auto raw = view(in).subspan(in.Pointer(), size);
    in.Pointer(in.Pointer() + size);
    type_ = static_cast<EStorageType>(type & ~ST_COMPRESSED);
    InitBuf(nullptr);
    if (type & ST_COMPRESSED) { auto bytes = decompress(raw); buffer_->Decode(view(bytes)); }
    else buffer_->Decode(raw);
    return true;
}
CStorageRecord::CStorageRecord(const CStorageRecord& rec) : name_(rec.name_) { for (const auto& i : rec.items_) AddItem(*i); }
void CStorageRecord::AddItem(const CStorageRecordItem& item) { items_.push_back(std::make_unique<CStorageRecordItem>(item)); }
CDataBuf* CStorageRecord::GetBuf(const wchar* column, EStorageType type) {
    for (const auto& item : items_) if (item->GetName() == column) return item->GetBuf(type);
    return nullptr;
}
std::uint32_t CStorageRecord::CalcUniqID(std::uint32_t seed) {
    auto crc = nameCrc(seed, name_);
    for (const auto& item : items_) crc = item->CalcUniqID(crc);
    return crc;
}
void CStorageRecord::Save(CBuf& out, bool compression) {
    out.WStr(name_); out.Add<std::uint32_t>(static_cast<std::uint32_t>(items_.size()));
    for (const auto& item : items_) item->Save(out, compression);
}
bool CStorageRecord::Load(CBuf& in) {
    name_ = in.WStr();
    const auto count = in.Get<std::uint32_t>();
    require(count <= (in.Len() - in.Pointer()) / 10);
    items_.clear();
    for (std::uint32_t i = 0; i < count; ++i) {
        auto item = std::make_unique<CStorageRecordItem>(nullptr);
        item->Load(in); items_.push_back(std::move(item));
    }
    return true;
}
void CStorage::AddRecord(const CStorageRecord& record) { records_.push_back(std::make_unique<CStorageRecord>(record)); }
void CStorage::DelRecord(const wchar* table) {
    std::erase_if(records_, [&](const auto& r) { return r->GetName() == table; });
}
CDataBuf* CStorage::GetBuf(const wchar* table, const wchar* column, EStorageType type) {
    for (const auto& record : records_) if (record->GetName() == table) return record->GetBuf(column, type);
    return nullptr;
}
bool CStorage::IsTablePresent(const wchar* table) {
    return std::any_of(records_.begin(), records_.end(), [&](const auto& r) { return r->GetName() == table; });
}
std::uint32_t CStorage::CalcUniqID() {
    std::uint32_t crc = 0xffffffff;
    for (const auto& r : records_) crc = r->CalcUniqID(crc);
    return crc;
}
void CStorage::Save(const wchar* filename, bool compression) { CBuf bytes; Save(bytes, compression); bytes.SaveInFile(filename); }
bool CStorage::Load(const wchar* filename) { CBuf bytes; bytes.LoadFromFile(filename); return Load(bytes); }
void CStorage::Save(CBuf& out, bool compression) {
    CBuf bytes;
    bytes.Add<std::uint32_t>(static_cast<std::uint32_t>(records_.size()));
    for (const auto& record : records_) record->Save(bytes, false);
    if (compression) bytes = compress(view(bytes));
    out.Clear(); out.Add<std::uint32_t>(0x47525453); out.Add<std::uint32_t>(compression ? 1 : 0);
    out.Add(bytes.Get(), bytes.Len());
}
bool CStorage::Load(CBuf& in) {
    try {
        in.Pointer(0);
        require(in.Get<std::uint32_t>() == 0x47525453);
        const auto version = in.Get<std::uint32_t>();
        require(version <= 1);
        CBuf decoded;
        auto* bytes = &in;
        if (version == 1) { decoded = decompress(view(in).subspan(8)); bytes = &decoded; }
        const auto count = bytes->Get<std::uint32_t>();
        require(count <= (bytes->Len() - bytes->Pointer()) / 6);
        std::vector<std::unique_ptr<CStorageRecord>> records;
        for (std::uint32_t i = 0; i < count; ++i) {
            auto record = std::make_unique<CStorageRecord>(m_Heap);
            record->Load(*bytes); records.push_back(std::move(record));
        }
        require(bytes->Pointer() == bytes->Len());
        records_ = std::move(records);
        return true;
    } catch (const CException&) { return false; }
      catch (const std::exception&) { return false; }
}
void CStorage::StoreBlockPar(const wchar *root, const CBlockPar &bp) {
    DTRACE();

    std::wstring root_name(root);

    CStorageRecord sr(root_name, m_Heap);
    sr.AddItem(CStorageRecordItem(L"0", ST_WCHAR));
    sr.AddItem(CStorageRecordItem(L"1", ST_WCHAR));
    sr.AddItem(CStorageRecordItem(L"2", ST_WCHAR));
    sr.AddItem(CStorageRecordItem(L"3", ST_WCHAR));
    AddRecord(sr);

    CDataBuf *propkey = GetBuf(root, L"0", ST_WCHAR);
    CDataBuf *propval = GetBuf(root, L"1", ST_WCHAR);

    int cnt = bp.ParCount();
    for (int i = 0; i < cnt; ++i) {
        propkey->AddWStr(bp.ParGetName(i));
        propval->AddWStr(bp.ParGet(i));
    }

    int uniq = 0;

    propkey = GetBuf(root, L"2", ST_WCHAR);
    propval = GetBuf(root, L"3", ST_WCHAR);
    cnt = bp.BlockCount();

    std::wstring uniq_s;
    for (int i = 0; i < cnt; ++i) {
        propkey->AddWStr(bp.BlockGetName(i));

        do {
            uniq_s = utils::format(L"%d", uniq);
            uniq++;
        }
        while (IsTablePresent(uniq_s.c_str()));

        propval->AddWStr(uniq_s);
        StoreBlockPar(uniq_s.c_str(), *bp.BlockGet(i));
    }
}

void CStorage::RestoreBlockPar(const wchar* root, CBlockPar& target) {
    require(root != nullptr);
    std::unordered_set<std::wstring> active;
    const auto restore = [&](auto&& self, const std::wstring& table, CBlockPar& block) -> void {
        require(active.size() < 256 && active.insert(table).second);
        auto* keys = GetBuf(table.c_str(), L"0", ST_WCHAR);
        auto* values = GetBuf(table.c_str(), L"1", ST_WCHAR);
        auto* childNames = GetBuf(table.c_str(), L"2", ST_WCHAR);
        auto* childTables = GetBuf(table.c_str(), L"3", ST_WCHAR);
        require(keys && values && childNames && childTables);
        require(keys->GetArraysCount() == values->GetArraysCount());
        require(childNames->GetArraysCount() == childTables->GetArraysCount());
        for (std::uint32_t i = 0; i < keys->GetArraysCount(); ++i)
            block.ParAdd(keys->GetAsWStr(i), values->GetAsWStr(i));
        for (std::uint32_t i = 0; i < childNames->GetArraysCount(); ++i)
            self(self, childTables->GetAsWStr(i), *block.BlockAdd(childNames->GetAsWStr(i)));
        active.erase(table);
    };
    restore(restore, std::wstring(root), target);
}

}  // namespace Base
