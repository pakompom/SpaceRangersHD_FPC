add_library(MatrixInput STATIC State.cpp)
target_include_directories(MatrixInput PUBLIC .)
target_link_libraries(MatrixInput PUBLIC MatrixPlatform)
