add_library(MatrixRuntime STATIC ${PROJECT_SOURCE_DIR}/MatrixLib/3G/Form.cpp)
target_include_directories(MatrixRuntime PUBLIC . ${PROJECT_SOURCE_DIR}/MatrixLib/3G)
target_link_libraries(MatrixRuntime PUBLIC MatrixBase)
