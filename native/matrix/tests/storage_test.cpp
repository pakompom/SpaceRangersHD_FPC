#include "Test.hpp"
#include "CStorage.hpp"
#include <MatrixPlatform/Binary.hpp>

int main() {
    CStorage storage;
    CStorageRecord record(L"properties");
    record.AddItem(CStorageRecordItem(L"name", ST_WCHAR));
    record.AddItem(CStorageRecordItem(L"value", ST_WCHAR));
    record.AddItem(CStorageRecordItem(L"numbers", ST_DOUBLE));
    storage.AddRecord(record);
    auto* names = storage.GetBuf(L"properties", L"name", ST_WCHAR);
    auto* values = storage.GetBuf(L"properties", L"value", ST_WCHAR);
    names->AddWStr(L"Карта"); values->AddWStr(L"\U0001f916");
    names->AddWStr(L"empty"); values->AddWStr(L"");
    auto* numbers = storage.GetBuf(L"properties", L"numbers", ST_DOUBLE);
    const int array = numbers->AddArray();
    numbers->AddToArray<double>(array, 1.25);
    CHECK(reinterpret_cast<std::uintptr_t>(numbers->GetFirst<double>(array)) % alignof(double) == 0);
    for (int i = 0; i < 50; ++i) storage.AddRecord(CStorageRecord(L"other" + std::to_wstring(i)));
    CHECK(names->GetAsWStr(0) == L"Карта"); // additions preserve buffer addresses
    storage.DelRecord(L"other0"); storage.DelRecord(L"other49");
    CHECK(!storage.IsTablePresent(L"other0") && storage.IsTablePresent(L"other1"));
    for (bool compression : {false, true}) {
        CBuf bytes; storage.Save(bytes, compression);
        CStorage restored;
        CHECK(restored.Load(bytes));
        CHECK(restored.GetBuf(L"properties", L"name", ST_WCHAR)->GetAsWStr(0) == L"Карта");
        CHECK(restored.GetBuf(L"properties", L"value", ST_WCHAR)->GetAsWStr(0) == L"\U0001f916");
        CHECK(restored.GetBuf(L"properties", L"value", ST_WCHAR)->GetAsWStr(1).empty());
        CHECK(*restored.GetBuf(L"properties", L"numbers", ST_DOUBLE)->GetFirst<double>(0) == 1.25);
        CHECK(restored.CalcUniqID() == storage.CalcUniqID());
        bytes.Len(bytes.Len() - 1);
        CHECK(!restored.Load(bytes));
        CHECK(restored.IsTablePresent(L"properties")); // failed load leaves previous state intact
    }
    CDataBuf data(nullptr, ST_BYTE);
    const std::uint8_t a[] = {1,2,3};
    data.SetArray<std::uint8_t>(data.AddArray(), a, 3);
    CBuf encoded = data.Encode();
    CHECK(encoded.Len() == 27);
    CHECK(Matrix::Binary::little<std::uint32_t>({encoded.Buff<std::uint8_t>(), encoded.Len()}) == 15);
    CDataBuf decoded(nullptr, ST_BYTE);
    decoded.Decode({encoded.Buff<std::uint8_t>(), encoded.Len()}); // table intentionally unaligned
    CHECK(decoded.GetArrayLength(0) == 3 && decoded.GetFirst<std::uint8_t>(0)[2] == 3);
    encoded.Buff<std::uint8_t>()[15] = 0xff;
    rejects<CException>([&] { decoded.Decode({encoded.Buff<std::uint8_t>(), encoded.Len()}); });
    CBlockPar properties;
    properties.LoadFromText(L"name=Карта\nchild {\n key=value\n}\n");
    CStorage tree; tree.StoreBlockPar(L"root", properties);
    CBlockPar recovered; tree.RestoreBlockPar(L"root", recovered);
    CHECK(recovered.ParGet(L"name") == L"Карта");
    CHECK(recovered.BlockGet(L"child")->ParGet(L"key") == L"value");
    CBlockPar invalid;
    rejects<CException>([&] { tree.RestoreBlockPar(L"missing", invalid); });
    tree.GetBuf(L"root", L"3", ST_WCHAR)->SetWStr(0, L"root");
    rejects<CException>([&] { tree.RestoreBlockPar(L"root", invalid); }); // cycle
}
