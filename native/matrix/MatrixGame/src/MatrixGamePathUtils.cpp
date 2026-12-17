// MatrixGame - SR2 Planetary battles engine
// Copyright (C) 2012, Elemental Games, Katauri Interactive, CHK-Games
// Licensed under GPLv2 or any later version; see LICENSE.
#include "MatrixGamePathUtils.hpp"
#include "CFile.hpp"
#include <MatrixPlatform/Paths.hpp>
#include <MatrixPlatform/File.hpp>
#include <MatrixPlatform/Text.hpp>

std::wstring PathToOutputFiles(const wchar_t* destination) {
#ifdef MATRIX_HOSTED
    const auto path = Base::CFile::WriteRoot() / Matrix::IO::pathFromUtf8(Matrix::Text::toUtf8(destination));
#else
    const auto locations = Matrix::IO::userDirectories("SpaceRangersHD");
    const auto path = std::wstring_view(destination) == L"Cache" ? locations.cache :
        locations.data / Matrix::IO::pathFromUtf8(Matrix::Text::toUtf8(destination));
#endif
    std::filesystem::create_directories(path);
    return Matrix::Text::fromUtf8(Matrix::IO::pathToUtf8(path));
}
