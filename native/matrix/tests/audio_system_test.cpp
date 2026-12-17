#include "Test.hpp"
#include "SoundSystem.hpp"
#include "SoundTestBackend.hpp"
#include <cmath>
#include <limits>

namespace {
bool near(float a, float b) { return std::abs(a - b) < .00001f; }
void configure(CBlockPar& block) {
    block.LoadFromText(L"dummy {\n path=Sound.Mute\n vol=0,0\n}\n"
        L"bclick {\n path=Sound.Клик 🤖\n vol=0.25,0.25\n pan=-0.5,-0.5\n}\n"
        L"base_doors_close {\n path=Sound.Loop\n looped=1\n vol=0,1\n pan=-1,1\n ttl=200,200\n attn=0\n}\n");
}
}
int main() {
    using namespace Matrix::Audio;
    CBlockPar source; configure(source);
    SoundCatalog catalog(source);
    CHECK(catalog.get(S_BCLICK).path == L"Sound.Клик 🤖");
    CHECK(catalog.get(L"missing").path == L"Sound.Mute");
    CHECK(catalog.size() == 3);
    CHECK(near(catalog.get(S_BCLICK).volume0, .25f));
    CHECK(catalog.get(S_DOORS_CLOSE).maxDistanceSquared() > 1E29f);
    rejects<std::out_of_range>([&] { catalog.get(S_NONE); });
    CBlockPar invalid;
    invalid.LoadFromText(L"bad {\n path=Sound.Bad\n ttl=1,-1\n}\n");
    rejects<std::invalid_argument>([&] { SoundCatalog bad(invalid); });
    invalid.LoadFromText(L"bad {\n path=Sound.Bad\n attn=-1\n}\n");
    rejects<std::invalid_argument>([&] { SoundCatalog bad(invalid); });

    SoundDefinition definition;
    definition.volume0 = 0; definition.volume1 = 1;
    definition.pan0 = -1; definition.pan1 = 1;
    auto levels = spatialLevels({}, {200, 0, 0}, definition);
    CHECK(near(levels.volume, 1) && near(levels.pan, 1));
    levels = spatialLevels({}, {-450, 0, 0}, definition);
    CHECK(near(levels.volume, .5f) && near(levels.pan, -1));
    levels = spatialLevels({}, {0, 700, 0}, definition);
    CHECK(near(levels.volume, 0) && near(levels.pan, 0));
    levels = spatialLevels({}, {}, definition);
    CHECK(near(levels.volume, 1) && near(levels.pan, 0));
    levels = spatialLevels({{100, 0, 0}, {0, 1, 0}}, {100, 100, 0}, definition);
    CHECK(near(levels.pan, 1));
    CHECK(spatialLevels({}, {std::numeric_limits<float>::infinity(), 0, 0}, definition).volume == 0);
    CHECK(soundPositionKey({40, 40, 40}) == 0x04000021U);
    for (float x : {-163800.f, -80.f, -40.f, 0.f, 40.f, 163800.f}) {
        const auto point = soundCellPosition(soundPositionKey({x, -x, 120}));
        CHECK(point.x == x && point.y == -x && point.z == 120);
    }
    const auto clamped = soundCellPosition(soundPositionKey({1E30f, -1E30f, -10}));
    CHECK(clamped.x == 163800 && clamped.y == -163800 && clamped.z == 0);

    SoundTestBackend backend;
    {
        SoundSystem sound(backend, source);
        source.Clear(); // Definitions and paths must be independent of the source.
        const auto click = sound.play(S_BCLICK);
        CHECK(sound.playing(click));
        CHECK(near(backend.records.begin()->second.volume, .25f));
        CHECK(near(backend.records.begin()->second.pan, -.5f));
        sound.stop(click);
        sound.add(S_DOORS_CLOSE, {40, 0, 0});
        CHECK(sound.positionCount() == 1 && backend.records.size() == 1);
        const auto handle = backend.records.begin()->first;
        sound.advance(100); sound.advance(200); sound.advance(300);
        CHECK(near(backend.records.at(handle).volume, .5f));
        sound.advance(400);
        CHECK(backend.records.empty() && sound.positionCount() == 0);
        sound.clear(); sound.advance(0);
        sound.add(S_DOORS_CLOSE, {40, 0, 0});
        sound.advance(300);
        const auto renewedHandle = backend.records.begin()->first;
        sound.add(S_DOORS_CLOSE, {40, 0, 0}, SL_ALL, SEF_SKIP);
        CHECK(backend.records.size() == 1 && backend.records.begin()->first == renewedHandle);
        sound.advance(400);
        CHECK(near(backend.records.begin()->second.volume, 1));
        sound.advance(600); CHECK(near(backend.records.begin()->second.volume, .5f));
        sound.advance(700); CHECK(backend.records.empty());
        sound.clear(); sound.advance(0);
        sound.add(S_DOORS_CLOSE, {40, 0, 0});
        sound.advance(100); sound.advance(0); // Rewinding the game clock does not age a voice.
        CHECK(backend.records.size() == 1);
        sound.advance(100); CHECK(near(backend.records.begin()->second.volume, 1));
        sound.clear(); sound.advance(0);
        auto oneShot = sound.catalog().get(S_DOORS_CLOSE);
        sound.addOneShot(oneShot, {40, 0, 0});
        CHECK(!backend.records.begin()->second.loop);
        sound.advance(1000); CHECK(backend.records.size() == 1); // Raw sounds do not inherit ambient TTL.
        backend.records.begin()->second.playing = false;
        sound.advance(1100); CHECK(backend.records.empty() && sound.positionCount() == 0);
        sound.add(S_DOORS_CLOSE, {40, 0, 0});
        sound.add(S_DOORS_CLOSE, {80, 0, 0});
        CHECK(sound.positionCount() == 2);
        for (auto& [_, record] : backend.records) record.playing = false;
        sound.advance(1200); CHECK(sound.positionCount() == 0); // All empty cells are removed.
        sound.advance(10000);
        sound.clear(); // Clearing mid-run must not reset the update clock.
        sound.add(S_DOORS_CLOSE, {40, 0, 0});
        sound.advance(10100);
        CHECK(backend.records.size() == 1 && near(backend.records.begin()->second.volume, 1));
        sound.play(S_DOORS_CLOSE);
    }
    CHECK(backend.records.empty() && !backend.badHandle);
    configure(source);
    source.BlockGet(L"base_doors_close")->ParSetAdd(L"ttl", L"0,0");
    SoundSystem zeroFade(backend, source);
    zeroFade.add(S_DOORS_CLOSE, {});
    zeroFade.advance(100);
    CHECK(backend.records.empty() && zeroFade.positionCount() == 0 && !backend.badHandle);
}
