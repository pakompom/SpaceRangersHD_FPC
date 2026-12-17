add_library(MatrixAudio STATIC HostSoundBackend.cpp VoicePool.cpp SoundCatalog.cpp SpatialSound.cpp SoundSystem.cpp)
target_include_directories(MatrixAudio PUBLIC .)
target_link_libraries(MatrixAudio PUBLIC MatrixBase)
