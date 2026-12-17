#include "RobotConfiguration.hpp"
#include "CFile.hpp"
#include "StringConstants.hpp"

RobotConfiguration::RobotConfiguration(const wchar_t* language) {
    std::wstring path = FILE_CONFIGURATION_LOCATION;
    if (language) { path += language; path += L'\\'; }
    path += FILE_CONFIGURATION;
    std::wstring resolved;
    if (Base::CFile::FileExist(resolved, path.c_str())) {
        if (!storage_.Load(resolved.c_str())) ERROR_S(L"Invalid compiled robot configuration: " + resolved);
        compiled_ = true;
    }
}
void RobotConfiguration::restoreData(Base::CBlockPar& target) {
    if (compiled_) {
        storage_.RestoreBlockPar(L"da", target);
        std::wstring override;
        if (Base::CFile::FileExist(override, L"cfg\\robots\\cfg.txt"))
            target.BlockGet(L"Config")->LoadFromTextFile(override);
    } else {
        target.LoadFromTextFile(L"cfg\\robots\\data.txt");
    }
}
void RobotConfiguration::restoreInterface(Base::CBlockPar& target) {
    if (compiled_) storage_.RestoreBlockPar(L"if", target);
    else target.LoadFromTextFile(IF_PATH);
}
