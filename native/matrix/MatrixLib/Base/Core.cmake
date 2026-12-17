add_library(MatrixBase STATIC
    ${CMAKE_CURRENT_LIST_DIR}/CBuf.cpp
    ${CMAKE_CURRENT_LIST_DIR}/CBlockPar.cpp
    ${CMAKE_CURRENT_LIST_DIR}/CException.cpp
    ${CMAKE_CURRENT_LIST_DIR}/CFile.cpp
    ${CMAKE_CURRENT_LIST_DIR}/CHeap.cpp
    ${CMAKE_CURRENT_LIST_DIR}/CMain.cpp
    ${CMAKE_CURRENT_LIST_DIR}/CRC32.cpp
    ${CMAKE_CURRENT_LIST_DIR}/DiagnosticFile.cpp
    ${CMAKE_CURRENT_LIST_DIR}/CReminder.cpp
    ${CMAKE_CURRENT_LIST_DIR}/CStorage.cpp
    ${CMAKE_CURRENT_LIST_DIR}/Tracer.cpp
    ${CMAKE_CURRENT_LIST_DIR}/random.cpp)
target_include_directories(MatrixBase PUBLIC ${CMAKE_CURRENT_LIST_DIR})
target_link_libraries(MatrixBase PUBLIC MatrixAssets PRIVATE ZLIB::ZLIB)
target_compile_definitions(MatrixBase PUBLIC $<$<CONFIG:Debug>:_DEBUG>)
