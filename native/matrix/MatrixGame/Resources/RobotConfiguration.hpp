#pragma once
#include "CStorage.hpp"

// Resource-only part of game startup. Uses CFile's configured roots/mounts and
// owns the compiled configuration until both data and interface are restored.
class RobotConfiguration {
    Base::CStorage storage_;
    bool compiled_ = false;
public:
    explicit RobotConfiguration(const wchar_t* language);
    void restoreData(Base::CBlockPar& target);
    void restoreInterface(Base::CBlockPar& target);
    bool isCompiled() const { return compiled_; }
};
