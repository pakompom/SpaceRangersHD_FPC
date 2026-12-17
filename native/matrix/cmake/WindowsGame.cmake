# Legacy Windows D3D9 game. Portable foundations are configured by the root.
find_package(DIRECTX9 REQUIRED)
if(MSVC)
    if(NOT DIRECTX9_FOUND)
        message(FATAL_ERROR "Could not find DirectX SDK")
    endif()
    include_directories(AFTER ${DIRECTX9_INCLUDE_DIRS})
endif()



list(APPEND COMPILE_DEFINITIONS MATRIXGAME_EXPORTS $<$<CONFIG:Release>:ASSERT_OFF>)

if(MSVC)
    set(COMPILE_OPTIONS
        $<$<CONFIG:Release>:/Zi /W3 /O2 /Ob2 /Oi /Ot /Oy /GF /EHsc /GS- /Gy->
        $<$<CONFIG:Debug>:/Zi /W3 /Od /GF /Gm- /RTCc /RTC1>
    )
    set(LINK_OPTIONS
        /SUBSYSTEM:WINDOWS /DYNAMICBASE:NO
        $<$<CONFIG:Release>:/INCREMENTAL:NO /OPT:REF /OPT:ICF>
        $<$<CONFIG:Debug>:/INCREMENTAL /DEBUG>
    )

    list(APPEND COMPILE_DEFINITIONS $<$<CONFIG:Release>:_CRT_SECURE_NO_WARNINGS> _AFX_NO_DEBUG_CRT NOMINMAX)

    # TODO: <codecvt> is deprecated since C++17. in future we should
    # use std::string everywhere and not cast string <-> wstring.
    # till then - here is a hotfix to suppress warnings
    list(APPEND COMPILE_DEFINITIONS _SILENCE_CXX17_CODECVT_HEADER_DEPRECATION_WARNING)
else()
    list(APPEND COMPILE_DEFINITIONS $<$<CONFIG:Debug>:_DEBUG>)

    # All the warnings below are potential bugs.
    # -Wno-... options should be fixed and removed.
    list(APPEND COMPILE_OPTIONS
        $<$<CONFIG:Release>:-Os>
        -ftrivial-auto-var-init=zero

        -Wall
        -Wextra
        -Wpedantic
        $<$<CXX_COMPILER_ID:GNU>:-Werror>

        -Wno-unknown-pragmas
        -Wno-reorder
        -Wno-sign-compare
        -Wno-unused-function
        -Wno-unused-variable
        $<$<CXX_COMPILER_ID:GNU>:-Wno-class-memaccess>
        -Wno-parentheses
        -Wno-switch
        -Wno-strict-aliasing
        -Wno-empty-body
        -Wno-pedantic
        -Wno-uninitialized
    )

    set(LINK_OPTIONS
        $<$<CONFIG:Release>:-static-libgcc -static-libstdc++>
    )
endif()

add_subdirectory(MatrixLib)
add_subdirectory(MatrixGame)

install(
    TARGETS MatrixGame
    CONFIGURATIONS Release
    RUNTIME DESTINATION ${CMAKE_CURRENT_SOURCE_DIR}/bin
    LIBRARY DESTINATION ${CMAKE_CURRENT_SOURCE_DIR}/bin
)
install(
    TARGETS MatrixGame
    CONFIGURATIONS Debug
    RUNTIME DESTINATION ${CMAKE_CURRENT_SOURCE_DIR}/bin/Debug
    LIBRARY DESTINATION ${CMAKE_CURRENT_SOURCE_DIR}/bin/Debug
)

if(MSVC)
    install(
        FILES $<TARGET_PDB_FILE:MatrixGame>
        CONFIGURATIONS Debug
        DESTINATION ${CMAKE_CURRENT_SOURCE_DIR}/bin/Debug
    )
endif()
