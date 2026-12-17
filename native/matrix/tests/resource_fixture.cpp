#include "resource_fixture.hpp"
#include "RobotConfiguration.hpp"
#include "RunGate.hpp"
#include "CFile.hpp"
#include "stupid_logger.hpp"
#include <optional>

logger_type lgr; // Loading the module must not open a file or query host paths.

extern "C" MATRIX_EXPORT int MATRIX_ENTRY MatrixTestStartResources(const char* dataRoot, const char* writeRoot,
    const char16_t* language, int failureStage, ResourceCounts* counts) noexcept {
    static Matrix::Runtime::RunGate gate;
    std::optional<Base::FileEnvironment> files;
    bool initialized = false;
    return gate.invoke([&] {
        if (!dataRoot || !writeRoot || !language || !counts) return 100;
        *counts = {};
        const auto previousData = Base::CFile::DataRoot();
        const auto previousWrite = Base::CFile::WriteRoot();
        const std::filesystem::path packages[]{"DATA/robots.pkg"};
        files.emplace(Matrix::IO::pathFromUtf8(dataRoot), Matrix::IO::pathFromUtf8(writeRoot), packages);
        // A log failure must not change startup's result.
        lgr.open(Base::CFile::WriteRoot() / "MatrixGame.log");
        Base::CMain::BaseInit(); initialized = true;
        if (failureStage == 1) throw std::runtime_error("Injected failure after mounting");
        {
            const auto nativeLanguage = Matrix::Text::fromUtf16(language);
            RobotConfiguration configuration(nativeLanguage.c_str());
            Base::CBlockPar data, interface;
            configuration.restoreData(data);
            if (failureStage == 2) throw std::runtime_error("Injected failure after restoring data");
            configuration.restoreInterface(interface);
            counts->data = static_cast<std::uint32_t>(data.BlockCount());
            counts->interface = static_cast<std::uint32_t>(interface.BlockCount());
            lgr.warning("Loaded {} data blocks and {} interface blocks")(counts->data, counts->interface);
        }
        // As in the production entry, these resources end after consumers.
        files.reset();
        if (Base::CFile::DataRoot() != previousData || Base::CFile::WriteRoot() != previousWrite) return 101;
        return 0;
    }, [&] {
        if (initialized) Base::CMain::BaseDeInit();
        files.reset();
        lgr.close();
    });
}
