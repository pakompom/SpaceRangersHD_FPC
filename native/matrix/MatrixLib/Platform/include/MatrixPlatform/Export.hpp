#pragma once
#ifdef _WIN32
#define MATRIX_EXPORT __declspec(dllexport)
#define MATRIX_IMPORT __declspec(dllimport)
#define MATRIX_CALL __stdcall
#define MATRIX_ENTRY __cdecl
#else
#define MATRIX_EXPORT __attribute__((visibility("default")))
#define MATRIX_IMPORT
#define MATRIX_CALL
#define MATRIX_ENTRY
#endif
