add_library(MatrixAssets STATIC ${CMAKE_CURRENT_LIST_DIR}/Pack.cpp)
target_include_directories(MatrixAssets PUBLIC ${CMAKE_CURRENT_LIST_DIR})
target_link_libraries(MatrixAssets PUBLIC MatrixPlatform PRIVATE ZLIB::ZLIB)
