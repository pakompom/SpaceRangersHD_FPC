// MatrixGame - SR2 Planetary battles engine
// Licensed under GPLv2 or any later version

#pragma once

// Scalar and geometry names retained by the original drawing interface.
// Keep these independent of host integer widths, including on LP64 systems.
#ifdef _WIN32
#ifndef NOMINMAX
#define NOMINMAX
#endif
#include <windows.h>
#else
#include <cstdint>
#include <cstring>

using BYTE = std::uint8_t;
using WORD = std::uint16_t;
using DWORD = std::uint32_t;
using UINT = unsigned;
using INT = int;
using BOOL = int;
using FLOAT = float;
using LONG = std::int32_t;
using HRESULT = std::int32_t;
using CHAR = char;
using WCHAR = wchar_t;
using LPVOID = void*;
using HWND = void*;
using HINSTANCE = void*;
struct RECT { LONG left, top, right, bottom; };
struct POINT { LONG x, y; };
using LPRECT = RECT*;
using LPPOINT = POINT*;
inline constexpr BOOL TRUE = 1;
inline constexpr BOOL FALSE = 0;
inline constexpr HRESULT S_OK = 0;
inline constexpr HRESULT E_FAIL = static_cast<HRESULT>(0x80004005u);
inline constexpr bool FAILED(HRESULT result) { return result < 0; }
inline constexpr bool SUCCEEDED(HRESULT result) { return result >= 0; }

inline void ZeroMemory(void* dst, std::size_t n) { if (n) std::memset(dst, 0, n); }
inline void CopyMemory(void* dst, const void* src, std::size_t n) { if (n) std::memcpy(dst, src, n); }
inline void MoveMemory(void* dst, const void* src, std::size_t n) { if (n) std::memmove(dst, src, n); }
#endif
