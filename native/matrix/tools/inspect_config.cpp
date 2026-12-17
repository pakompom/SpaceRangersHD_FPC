#include "RobotConfiguration.hpp"
#include "CFile.hpp"
#include "SoundCatalog.hpp"
#include <iostream>

int main(int argc, char** argv) {
    try {
        if (argc != 3) { std::cerr << "Usage: MatrixInspectConfig GAME_DIRECTORY LANGUAGE\n"; return 2; }
        const auto before = std::filesystem::current_path();
        const auto originalData = Base::CFile::DataRoot();
        const auto originalWrite = Base::CFile::WriteRoot();
        const std::filesystem::path packages[]{"DATA/robots.pkg"};
        const auto language = Matrix::Text::fromUtf8(argv[2]);
        // Repeat to exercise configuration ownership and teardown in one host.
        for (int iteration = 0; iteration < 2; ++iteration) {
            // Read-only inspector: no output is created by this scope.
            Base::FileEnvironment files(Matrix::IO::pathFromUtf8(argv[1]), originalWrite, packages);
            RobotConfiguration config(language.c_str());
            Base::CBlockPar data, interface;
            config.restoreData(data); config.restoreInterface(interface);
            if (data.BlockCount() == 0 || interface.BlockCount() == 0)
                throw std::runtime_error("Empty game configuration");
            // Core startup consumers require these blocks.
            data.BlockGet(L"Config"); data.BlockGet(L"AIRobotType");
            const Matrix::Audio::SoundCatalog sounds(*data.BlockGet(L"Sounds"));
            for (int sound = 0; sound < S_SPECIAL_SLOT; ++sound) sounds.get(static_cast<ESound>(sound));
            std::cout << (config.isCompiled() ? "Compiled" : "Text") << " configuration: "
                      << data.BlockCount() << " data blocks, " << interface.BlockCount() << " interface blocks\n";
            std::cout << "Sound catalog: " << sounds.size() << " definitions, " << S_SPECIAL_SLOT << " game bindings\n";
        }
        if (Base::CFile::DataRoot() != originalData || Base::CFile::WriteRoot() != originalWrite)
            throw std::runtime_error("Resource startup did not restore the caller's roots");
        if (before != std::filesystem::current_path()) throw std::runtime_error("Resource startup changed the host directory");
    } catch (const Base::CException& e) {
        std::cerr << Matrix::Text::toUtf8(e.Info()) << '\n'; return 1;
    } catch (const std::exception& e) {
        std::cerr << e.what() << '\n'; return 1;
    }
}
