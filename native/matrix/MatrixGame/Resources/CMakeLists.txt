add_library(MatrixGameResources STATIC RobotConfiguration.cpp)
target_include_directories(MatrixGameResources PUBLIC . PRIVATE ../src)
target_link_libraries(MatrixGameResources PUBLIC MatrixBase)
