#include "Test.hpp"
#include "RobotConfiguration.hpp"
#include "CFile.hpp"
#include <chrono>

int main() {
    namespace IO = Matrix::IO;
    CBlockPar hints;
    hints.ParSetAdd(L"_turret_structure", 8000.f / 10);
    CHECK(hints.ParGet(L"_turret_structure") == L"800");
    hints.ParSetAdd(L"_turret_structure", 8005.f / 10);
    CHECK(hints.ParGet(L"_turret_structure") == L"800.5");
    hints.ParSetAdd(L"_turret_structure", 0.00000001);
    CHECK(hints.ParGet(L"_turret_structure") == L"0.00000001");
    hints.ParSetAdd(L"_turret_structure", 0.0);
    CHECK(hints.ParGet(L"_turret_structure") == L"0");

    const auto root = IO::fs::temp_directory_path() / ("matrix-config-" + std::to_string(std::chrono::steady_clock::now().time_since_epoch().count()));
    IO::fs::create_directories(root / "CFG" / "Rus");
    IO::fs::create_directories(root / "CFG" / "Robots");
    CFile::SetDataRoot(Matrix::Text::fromUtf8(IO::pathToUtf8(root)));
    CFile::SetWriteRoot(Matrix::Text::fromUtf8(IO::pathToUtf8(root)));
    CBlockPar data, interface;
    data.LoadFromText(L"Config {\n Volume=0.5\n}\nName=Карта\n");
    interface.LoadFromText(L"Main {\n Caption=Привет\n}\n");
    CStorage compiled;
    compiled.StoreBlockPar(L"da", data); compiled.StoreBlockPar(L"if", interface);
    compiled.Save(L"CFG/Rus/robots.dat", true);
    RobotConfiguration config(L"rus"); // legacy case-insensitive lookup
    CHECK(config.isCompiled());
    CBlockPar restored, ui;
    config.restoreData(restored); config.restoreInterface(ui);
    CHECK(restored.ParGet(L"Name") == L"Карта");
    CHECK(ui.BlockGet(L"Main")->ParGet(L"Caption") == L"Привет");

    CBlockPar override; override.LoadFromText(L"Volume=0.75\n");
    override.SaveInTextFile(L"CFG/Robots/cfg.txt", true);
    CBlockPar overridden; config.restoreData(overridden);
    CHECK(overridden.BlockGet(L"Config")->ParGet(L"Volume").GetDouble() == .75);

    data.SaveInTextFile(L"CFG/Robots/data.txt", true);
    interface.SaveInTextFile(L"CFG/Robots/iface.txt", false);
    RobotConfiguration fallback(L"MissingLanguage");
    CHECK(!fallback.isCompiled());
    CBlockPar textData, textUI;
    fallback.restoreData(textData); fallback.restoreInterface(textUI);
    CHECK(textData.ParGet(L"Name") == L"Карта");
    CHECK(textUI.BlockGet(L"Main")->ParGet(L"Caption") == L"Привет");
    CBuf bad; bad.StrNZ("invalid"); bad.SaveInFile(L"CFG/Rus/robots.dat");
    rejects<CException>([] { RobotConfiguration broken(L"rus"); });
    IO::fs::remove_all(root);
}
