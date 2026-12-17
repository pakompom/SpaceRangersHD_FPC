# A separate native harness over the game's actual map serialization code.
# It has no window or renderer; the engine keeps its existing debug drawing.
add_library(MatrixMapData STATIC
    ${PROJECT_SOURCE_DIR}/MatrixGame/src/Logic/MatrixRoadNetwork.cpp
    ${PROJECT_SOURCE_DIR}/MatrixGame/src/MatrixGamePathUtils.cpp)
target_include_directories(MatrixMapData PUBLIC ${PROJECT_SOURCE_DIR}/MatrixGame/src/Logic ${PROJECT_SOURCE_DIR}/MatrixGame/src)
target_compile_definitions(MatrixMapData PRIVATE _DISABLE_AI_HELPERS)
target_link_libraries(MatrixMapData PUBLIC MatrixBase)
add_executable(MatrixInspectMaps inspect_maps.cpp)
target_link_libraries(MatrixInspectMaps PRIVATE MatrixMapData)
