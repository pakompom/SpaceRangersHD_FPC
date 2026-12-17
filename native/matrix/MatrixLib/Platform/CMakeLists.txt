add_library(MatrixPlatform STATIC src/Text.cpp src/File.cpp src/SharedLibrary.cpp src/Paths.cpp)
target_include_directories(MatrixPlatform PUBLIC include)
target_link_libraries(MatrixPlatform PUBLIC MatrixBuildOptions)
target_link_libraries(MatrixPlatform PRIVATE ${CMAKE_DL_LIBS})

if(WIN32)
    target_link_libraries(MatrixPlatform PRIVATE shell32 ole32 uuid)
endif()
