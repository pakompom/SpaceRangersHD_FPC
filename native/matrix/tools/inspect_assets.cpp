#include "Pack.hpp"
#include "CStorage.hpp"
#include "CBitmap.hpp"
#include <iostream>

int main(int argc, char** argv) {
    try {
        if (argc < 2 || argc > 3 || (argc == 3 && std::string_view(argv[2]) != "--verify" && std::string_view(argv[2]) != "--verify-storage" && std::string_view(argv[2]) != "--verify-images")) {
            std::cerr << "Usage: MatrixInspectAssets PACKAGE [--verify|--verify-storage|--verify-images]\n";
            return 2;
        }
        const bool verify = argc == 3;
        Matrix::Assets::Package package(Matrix::IO::pathFromUtf8(argv[1]));
        std::uint64_t total = 0;
        std::size_t compressed = 0;
        std::size_t storages = 0;
        std::size_t images = 0;
        for (const auto& entry : package.entries()) {
            total += entry.size;
            compressed += entry.compressed;
            if (verify) {
                auto data = package.read(entry.path);
                if (std::string_view(argv[2]) == "--verify-images" && data.size() >= 8 && std::memcmp(data.data(), "\x89PNG\r\n\x1a\n", 8) == 0) {
                    CBitmap bitmap;
                    if (data.size() > INT32_MAX || !bitmap.LoadFromPNG(data.data(), static_cast<int>(data.size())))
                        throw std::runtime_error("PNG decode failed: " + entry.path);
                    ++images;
                }
                if (std::string_view(argv[2]) == "--verify-storage" && data.size() >= 4 && std::memcmp(data.data(), "STRG", 4) == 0) {
                    CBuf bytes; bytes.Add(data.data(), data.size());
                    CStorage storage;
                    if (!storage.Load(bytes)) throw std::runtime_error("Storage decode failed: " + entry.path);
                    CBuf encoded; storage.Save(encoded, true);
                    CStorage restored;
                    if (!restored.Load(encoded) || restored.CalcUniqID() != storage.CalcUniqID())
                        throw std::runtime_error("Storage round trip failed: " + entry.path);
                    ++storages;
                }
            }
        }
        std::cout << package.entries().size() << " files, " << compressed << " compressed, "
                  << total << " decoded bytes" << (verify ? "; all assets decoded successfully" : "") << '\n';
        if (images) std::cout << images << " PNG images decoded\n";
        if (storages) std::cout << storages << " storage files loaded and round-tripped\n";
    } catch (const Base::CException& e) {
        std::cerr << Matrix::Text::toUtf8(e.Info()) << '\n';
        return 1;
    } catch (const std::exception& e) {
        std::cerr << e.what() << '\n';
        return 1;
    }
}
