// MatrixGame - SR2 Planetary battles engine
// Licensed under GPLv2 or any later version; see LICENSE.
#include "Session.hpp"
#include "BattleHost.hpp"
#include "MatrixMap.hpp"
#include "MatrixLogic.hpp"
#include "MatrixObjectBuilding.hpp"
#include "MatrixObjectCannon.hpp"
#include "Interface/CInterface.h"
#include "Interface/CIFaceMenu.h"
#include "Interface/CIFaceStatic.h"
#include "MatrixRobot.hpp"
#include "Image.hpp"
#include "input.hpp"
#include <MatrixPlatform/RenderTarget.h>
#include "Test.hpp"
#include <MatrixPlatform/File.hpp>
#include <MatrixPlatform/Input.hpp>
#include <algorithm>
#include <chrono>
#include <filesystem>
#include <iostream>
#include <memory>
#include <set>

namespace {
using Matrix::Input::Event;
namespace fs = std::filesystem;
using Matrix::Input::Key;

struct Output {
    fs::path directory;
    Output() {
        const auto id = std::to_string(std::chrono::steady_clock::now().time_since_epoch().count());
        int suffix = 0;
        do {
            directory = fs::temp_directory_path() / ("matrix-battle-" + id + "-" + std::to_string(suffix++));
        } while (!fs::create_directory(directory));
    }
    ~Output() {
        std::error_code ec;
        fs::remove_all(directory, ec);
    }
};

int renderErrors;
struct Device {
    static void commit() { sg_commit(); ++host.frame; }
    inline static MatrixRenderDevice host{0, 0, commit, {}, nullptr};
    Device() { setup(); }
    static void setup() {
        sg_desc desc{};
        desc.image_pool_size = 4096;
        desc.view_pool_size = 8192;
        desc.pipeline_pool_size = 1024;
        desc.sampler_pool_size = 256;
        desc.buffer_pool_size = 4096;
        desc.uniform_buffer_size = 16 * 1024 * 1024;
        desc.environment.defaults.color_format = SG_PIXELFORMAT_RGBA8;
        desc.environment.defaults.depth_format = SG_PIXELFORMAT_DEPTH_STENCIL;
        desc.environment.defaults.sample_count = 1;
        desc.logger.func = [](const char*, uint32_t level, uint32_t item, const char* message,
                              uint32_t line, const char*, void*) {
            if (level <= 1 && renderErrors++ < 10)
                std::cerr << "Sokol error " << item << " at " << line << ": " << (message ? message : "") << '\n';
        };
        sg_setup(&desc);
        CHECK(sg_isvalid());
        ++host.generation;
    }
    static void reset() { sg_shutdown(); setup(); }
    ~Device() { sg_shutdown(); }
};

struct Callbacks {
    bool invalid = false, rejectText = false, resetWhileLoading = false;
    int texts = 0, screenshots = 0, cursorFrames = 0;
    float progress = 0, music = 1, cancelAt = 2;
    std::set<std::uintptr_t> images, sounds;
} observed;
RobotSoundHandle MATRIX_CALL createSound(RobotChar*, int, int) {
    static RobotSoundHandle id = ~RobotSoundHandle(0);
    observed.sounds.insert(id);
    return id--;
}
void MATRIX_CALL destroySound(RobotSoundHandle sound) {
    if (!observed.sounds.erase(sound)) observed.invalid = true;
}
void MATRIX_CALL playSound(RobotSoundHandle sound) {
    if (!observed.sounds.count(sound)) observed.invalid = true;
}
int MATRIX_CALL playing(RobotSoundHandle sound) { playSound(sound); return 0; }
void MATRIX_CALL setValue(RobotSoundHandle sound, float) { playSound(sound); }
void MATRIX_CALL text(const RobotChar*, const RobotChar*, std::uint32_t, int width, int height,
                      int, int, int, int, int, const MatrixTextRect*, MatrixTextImage* result) {
    // Match the host's ownership and pitch even without actual font assets.
    width = width > 0 ? width : 64;
    height = height > 0 ? height : 20;
    auto* bytes = new std::uint8_t[std::size_t(width) * height * 4]{};
    auto handle = reinterpret_cast<std::uintptr_t>(bytes);
    *result = {handle, bytes, std::uint32_t(width * 4), width, height};
    if (observed.rejectText) result->m_Pitch = 0;
    observed.images.insert(handle);
    ++observed.texts;
}
void MATRIX_CALL freeText(MatrixTextImage* image) {
    if (!observed.images.erase(image->m_Image)) observed.invalid = true;
    else delete[] image->m_Buf;
    *image = {};
}
int MATRIX_CALL progress(float fraction) {
    // The host pumps events and can restore the graphics device here.
    if (observed.resetWhileLoading && observed.progress < .9f && fraction >= .9f)
        Device::reset();
    observed.progress = fraction;
    return fraction < observed.cancelAt;
}
float MATRIX_CALL musicVolume() { return observed.music; }
void MATRIX_CALL setMusicVolume(float value) { observed.music = value; }
int cursor(void*, const Matrix::Input::CursorSheet* sheet, int frame) {
    if (sheet) {
        if (!sheet->rgba || sheet->pitch < 4 * sheet->size || sheet->columns <= 0 ||
            sheet->size <= 0 || sheet->count <= 0) observed.invalid = true;
        observed.cursorFrames = sheet->count;
    }
    if (frame < -1 || frame >= observed.cursorFrames) observed.invalid = true;
    return 1;
}
void screenshot(void*) { ++observed.screenshots; }

void battle(MatrixLaunch launch, MatrixDisplay output, const std::string& map, int frames,
            int expectedResult = 0, bool pilot = false) {
    std::cerr << "Loading " << map << '\n';
    observed = {};
    observed.resetWhileLoading = expectedResult == 1;
    auto target = *output.target;
    target.generation = Device::host.generation;
    output.target = &target;
    auto name = Base::robotText(Matrix::Text::fromUtf8(map));
    launch.map = name.c_str();
    MatrixError error{};
    MatrixSession* session = matrix_session_begin(&launch, &output, &error);
    if (!session) throw std::runtime_error(error.message);
    const auto release = [](MatrixSession* s) { matrix_session_end(s, nullptr, nullptr); };
    std::unique_ptr<MatrixSession, decltype(release)> owner(session, release);
    CHECK(!matrix_session_begin(&launch, &output, nullptr));
    CHECK(observed.progress > .9f);
    if (observed.resetWhileLoading) CHECK(target.generation != Device::host.generation);
    CHECK(observed.texts > 0);
    if (output.cursor) CHECK(observed.cursorFrames > 0);

    const auto step = [&](int elapsed, std::initializer_list<Event> events) {
        const int status = matrix_session_step(session, elapsed, 0, events.begin(), int(events.size()), &error);
        if (status == MatrixFailure) throw std::runtime_error(error.message);
        return status;
    };
    const auto press = [&](Key code) {
        return step(0, {{Event::KeyDown, code}, {Event::KeyUp, code}});
    };
    const auto draw = [&] {
        target.generation = Device::host.generation;
        if (matrix_session_draw(session, output.target, &error) == MatrixFailure)
            throw std::runtime_error(error.message);
        Device::commit();
    };

    CHECK(step(10, {{Event::Motion, 0, 512, 384}}) == MatrixRunning);
    draw();
    CHECK(step(10, {{Event::Focus, 0}}) == MatrixRunning);
    const int paused = g_MatrixMap->GetTime();
    CHECK(step(5000, {}) == MatrixRunning);
    CHECK(g_MatrixMap->GetTime() == paused);
    CHECK(step(5000, {{Event::Focus, 1}}) == MatrixRunning);
    CHECK(press(Key::F9) == MatrixRunning && observed.screenshots == 1);
    CHECK(press(Key::Enter) == MatrixRunning);
    CHECK(step(16, {{Event::Wheel, 0, 512, 384, 0, 1}}) == MatrixRunning);
    if (expectedResult == 4) {
        // Custom maps can have unmatched lightning endpoints. A matched
        // pair must also survive one endpoint expiring before its partner.
        const auto pos = g_MatrixMap->m_Camera.GetFrustumCenter();
        g_MatrixMap->AddEffectSpawner(pos.x, pos.y, 50, 0, L"4,20,40,orphan,100,FFFFFFFF,2,1");
        g_MatrixMap->AddEffectSpawner(pos.x + 20, pos.y, 50, 0, L"4,20,40,pair,100,FFFFFFFF,2,1");
        g_MatrixMap->AddEffectSpawner(pos.x + 60, pos.y, 50, 160, L"4,20,40,pair,100,FFFFFFFF,2,1");
        const auto lightningCount = [] {
            int count = 0;
            for (auto *effect = g_MatrixMap->m_EffectsFirst; effect; effect = effect->m_Next)
                if (effect->GetType() == EFFECT_LIGHTENING) ++count;
            return count;
        };
        for (int i = 0; i < 5; ++i) CHECK(step(20, {}) == MatrixRunning);
        CHECK(lightningCount() == 1);
        for (int i = 0; i < 15; ++i) CHECK(step(20, {}) == MatrixRunning);
        CHECK(lightningCount() == 0);

        // The Training base starts selected. Only visible queue portraits
        // accept clicks, including the small slots and the promoted robot.
        auto* base = g_MatrixMap->GetPlayerSide()->m_ActiveObject;
        CHECK(base && base->IsBuilding());
        auto& queue = base->AsBuilding()->m_BS;
        const auto click = [&](int x, int y) {
            CHECK(step(20, {{Event::ButtonDown, Key::MouseLeft, x, y},
                            {Event::ButtonUp, Key::MouseLeft, x, y}}) == MatrixRunning);
            draw();
        };
        unsigned time = 900;
        const auto tap = [&](int x, int y) {
            time += 400;
            CHECK(step(16, {{Event::FingerDown, 0, x, y, time, 1.f},
                            {Event::FingerUp, 0, x, y, time + 35, 1.f}}) == MatrixRunning);
            draw();
        };
        draw();
        auto* player = g_MatrixMap->GetPlayerSide();
        // A held control describes itself without activating on release.
        CHECK(step(10, {{Event::FingerDown, 0, 938, 633, 100, 1}}) == MatrixRunning);
        CHECK(!g_IFaceList->HasHint());
        for (int i = 0; i < 5; ++i) CHECK(step(100, {}) == MatrixRunning);
        CHECK(g_IFaceList->HasHint());
        CHECK(step(20, {{Event::FingerUp, 0, 938, 633, 630, 1}}) == MatrixRunning);
        CHECK(!g_IFaceList->HasHint() && !player->m_ConstructPanel->IsActive());
        tap(938, 633);
        CHECK(!g_IFaceList->HasHint() && player->m_ConstructPanel->IsActive());
        auto* chassis = g_IFaceList->m_ChassisPilon;
        CHECK(chassis && chassis->GetVisibility());
        const int original = int(chassis->m_Param2);
        const auto chooseChassis = [&](int kind) {
            tap(int(chassis->m_PosElInX + chassis->m_xSize / 2), int(chassis->m_PosElInY + chassis->m_ySize / 2));
            CHECK(g_PopupMenu->GetMenuParent() == MENU_PARENT_CHASSIS);
            if (kind != original) {
                Device::reset();
                draw();
            }
            const auto* frame = g_PopupMenu->GetRamka();
            CHECK(frame->m_PosElInX >= 0 && frame->m_PosElInY >= 0);
            CHECK(frame->m_PosElInX + frame->m_xSize <= g_ScreenX && frame->m_PosElInY + frame->m_ySize <= g_ScreenY);
            auto* row = CIFaceMenu::m_MenuGraphics->m_FirstElement;
            while (row && (row->m_nId != POPUP_SELECTOR_CATCHERS_ID || row->m_iParam != kind - 1))
                row = row->m_NextElement;
            CHECK(row && row->m_ySize >= 36);
            tap(int(row->m_PosElInX + row->m_xSize / 2), int(row->m_PosElInY + row->m_ySize - 1));
            CHECK(g_PopupMenu->GetMenuParent() == MENU_PARENT_UNDEF);
            CHECK(player->m_ConstructPanel->IsActive() && int(chassis->m_Param2) == kind);
        };
        chooseChassis(original == 1 ? 2 : 1);
        chooseChassis(original);
        tap(765, 550); // also accept a tap beside the small quantity button
        click(778, 549);
        // Resource availability can change between selecting the quantity
        // and confirming the build. Do not charge a partial order.
        int price[MAX_RESOURCES];
        player->m_Constructor->GetConstructionPrice(price);
        const int titanium = player->GetResourcesAmount(TITAN);
        CHECK(price[TITAN] > 0 && titanium >= 3 * price[TITAN]);
        player->SetResourceAmount(TITAN, 2 * price[TITAN]);
        player->m_Constructor->RemoteBuild(nullptr);
        CHECK(!queue.GetItemsCnt() && player->m_ConstructPanel->IsActive());
        CHECK(player->GetResourcesAmount(TITAN) == 2 * price[TITAN]);
        player->SetResourceAmount(TITAN, titanium);
        click(778, 549);
        click(778, 549);
        click(837, 564); // build
        CHECK(queue.GetItemsCnt() == 3);
        auto* queued = queue.GetTopItem()->AsRobot();
        auto* icon = queued->GetMedTexture();
        const auto checkPortrait = [](CTextureManaged* texture, int size) {
            CHECK(texture && texture->GetSizeX() == size && texture->GetSizeY() == size);
            const auto& image = *texture->DX()->image();
            CHECK(image.target() && image.modified && image.pixels.bytes.empty());
            CHECK(image.gpu && image.gpu->generation == Device::host.generation);
        };
        checkPortrait(icon, 64);
        checkPortrait(queued->GetBigTexture(), 256);
        Device::reset();
        draw();
        CHECK(queued->GetMedTexture() == icon);
        for (auto* item = queue.GetTopItem(); item; item = item->m_NextStackItem) {
            checkPortrait(item->AsRobot()->GetMedTexture(), 64);
            checkPortrait(item->AsRobot()->GetBigTexture(), 256);
        }
        tap(685, 696); // cancel only the second robot through the touch margin
        CHECK(queue.GetItemsCnt() == 2);
        click(700, 640);
        CHECK(queue.GetItemsCnt() == 1);
        click(700, 640);
        CHECK(queue.GetItemsCnt() == 0);

        // A release between ticks must use the final coordinates, even if
        // the previous preview was invalid. Aim slightly off the pad centre.
        Base::CPoint pads[MAX_PLACES];
        auto* building = base->AsBuilding();
        const int initial = building->m_TurretsHave;
        const int available = building->GetPlacesForTurrets(pads);
        CHECK(available > 0);
        const float x = pads[0].x * GLOBAL_SCALE_MOVE, y = pads[0].y * GLOBAL_SCALE_MOVE;
        const auto pad = g_MatrixMap->m_Camera.Project({x, y, g_MatrixMap->GetZ(x, y)}, g_MatrixMap->GetIdentityMatrix());
        g_IFaceList->BeginBuildTurret(1);
        CHECK(player->m_CurrentAction == BUILDING_TURRET);
        tap(int(pad.x) + 18, int(pad.y));
        CHECK(player->m_CurrentAction == NOTHING_SPECIAL);
        CHECK(queue.GetItemsCnt() == 1 && queue.GetTopItem()->IsCannon());
        CHECK(queue.GetTopItem()->AsCannon()->m_Place == g_MatrixMap->m_RN.FindInPL(pads[0]));
        CHECK(building->GetPlacesForTurrets(pads) == available - 1);
        CHECK(building->m_TurretsHave == initial + 1);
        const auto limit = building->m_TurretsMax;
        building->m_TurretsMax = EBuildingTurrets(building->m_TurretsHave);
        CHECK(building->GetPlacesForTurrets(pads) == 0);
        g_IFaceList->BeginBuildTurret(1);
        CHECK(player->m_CurrentAction == NOTHING_SPECIAL);
        building->m_TurretsMax = limit;
        queue.DeleteItem(1);
        CHECK(building->m_TurretsHave == initial && building->GetPlacesForTurrets(pads) == available);

        // A mouse click can arrive before another preview tick. After
        // destruction the debris must no longer own the building's slot.
        g_IFaceList->BeginBuildTurret(1);
        player->UpdateTurretPreview({0, 0});
        CHECK(!player->m_CannonForBuild.m_CanBuildFlag);
        click(int(pad.x), int(pad.y));
        CHECK(queue.GetItemsCnt() == 1 && queue.GetTopItem()->IsCannon());
        auto* turret = queue.GetTopItem()->AsCannon();
        queue.TickTimer(g_Config.m_Timings[UNIT_TURRET]);
        CHECK(!queue.GetItemsCnt() && turret->m_ParentBuilding == building);
        CHECK(turret->Damage(WEAPON_INSTANT_DEATH, turret->GetGeoCenter(), {}, 0, nullptr));
        CHECK(!turret->m_ParentBuilding && building->m_TurretsHave == initial);
        CHECK(building->GetPlacesForTurrets(pads) == available);

        // The same movement pans or selects based on contact time, even
        // when SDL delivered every sample during one stalled frame.
        auto& camera = g_MatrixMap->m_Camera;
        const auto start = camera.GetXYStrategy();
        CHECK(step(0, {{Event::FingerDown, 0, 420, 325, 1000, 1},
                       {Event::FingerMove, 0, 470, 380, 1030, 1},
                       {Event::FingerUp, 0, 470, 380, 1080, 1}}) == MatrixRunning);
        const auto delta = camera.GetXYStrategy() - start;
        CHECK(D3DXVec2Length(&delta) > 1 && !g_MatrixMap->m_Selection.Active());
        const auto settled = camera.GetXYStrategy();
        CHECK(step(20, {}) == MatrixRunning && camera.GetXYStrategy() == settled);
        CHECK(step(0, {{Event::FingerDown, 0, 470, 380, 1200, 1},
                       {Event::FingerMove, 0, 420, 325, 1230, 1},
                       {Event::FingerUp, 0, 420, 325, 1235, 1}}) == MatrixRunning);
        const auto lift = camera.GetXYStrategy();
        CHECK(step(20, {}) == MatrixRunning);
        const auto glide = camera.GetXYStrategy() - lift;
        CHECK(D3DXVec2Dot(&glide, &delta) < 0 && D3DXVec2Length(&glide) < D3DXVec2Length(&delta));
        CHECK(step(0, {{Event::FingerDown, 0, 420, 325, 2000, 1},
                       {Event::FingerMove, 0, 470, 380, 2230, 1}}) == MatrixRunning);
        CHECK(g_MatrixMap->m_Selection.Active());
        CHECK(step(0, {{Event::Cancel}}) == MatrixRunning);
        CHECK(!g_MatrixMap->m_Selection.Active());

        // Switching devices cancels pointer capture but preserves physical
        // modifiers. Late releases must not steal control back.
        CHECK(step(0, {{Event::KeyDown, Key::LeftShift},
                       {Event::ButtonDown, Key::MouseLeft, 420, 325},
                       {Event::ButtonDown, Key::MouseMiddle, 420, 325}}) == MatrixRunning);
        CHECK(g_MatrixMap->m_Selection.Active() && g_MatrixMap->IsMouseCam());
        CHECK(step(0, {{Event::FingerDown, 0, 470, 380, 2400, 1}}) == MatrixRunning);
        CHECK(!g_MatrixMap->m_Selection.Active() && !g_MatrixMap->IsMouseCam());
        CHECK(!Input::isVKeyPressed(Key::MouseLeft) && !Input::isVKeyPressed(Key::MouseMiddle));
        CHECK(step(0, {{Event::ButtonUp, Key::MouseLeft, 420, 325},
                       {Event::ButtonUp, Key::MouseMiddle, 420, 325}}) == MatrixRunning);
        CHECK(Input::usingTouch() && Input::isVKeyPressed(Key::Shift));
        CHECK(step(0, {{Event::KeyUp, Key::LeftShift}, {Event::Motion, 0, 420, 325},
                       {Event::FingerMove, 0, 510, 420, 2650, 1},
                       {Event::FingerUp, 0, 510, 420, 2670, 1}}) == MatrixRunning);
        CHECK(!Input::usingTouch() && !g_MatrixMap->m_Selection.Active());

        // Two separate 64-bit contacts sharing low bits must stay distinct.
        constexpr auto a = 1LL << 33, b = 2LL << 33;
        const auto yaw = camera.GetAngleZ();
        const auto pitch = camera.GetAngleX();
        CHECK(step(20, {{Event::FingerDown, 0, 430, 310, 3000, 1, 0, a},
                        {Event::FingerDown, 0, 610, 310, 3010, 1, 0, b},
                        {Event::FingerMove, 0, 390, 345, 3050, 1, 0, a},
                        {Event::FingerMove, 0, 650, 453, 3050, 1, 0, b},
                        {Event::FingerUp, 0, 390, 345, 3060, 1, 0, a},
                        {Event::FingerUp, 0, 650, 453, 3060, 1, 0, b}}) == MatrixRunning);
        CHECK(std::abs(camera.GetAngleZ() - yaw) > .01f);
        CHECK(std::abs(camera.GetAngleX() - pitch) > .001f);
        CHECK(step(20, {{Event::FingerDown, 0, 430, 310, 3110, 1, 0, a},
                        {Event::FingerDown, 0, 610, 310, 3120, 1, 0, b},
                        {Event::FingerUp, 0, 430, 310, 3180, 1, 0, a},
                        {Event::FingerUp, 0, 610, 310, 3190, 1, 0, b}}) == MatrixRunning);
        CHECK(std::abs(camera.GetAngleZ() - yaw) < .001f);
        CHECK(std::abs(camera.GetAngleX() - pitch) < .001f);
    }
    if (expectedResult) {
        CHECK(step(10, {{Event::ButtonDown, Key::MouseLeft, 420, 325},
                        {Event::Motion, 0, 520, 425},
                        {Event::ButtonUp, Key::MouseLeft, 520, 425}}) == MatrixRunning);
        CHECK(step(10, {{Event::ButtonDown, Key::MouseMiddle, 420, 325},
                        {Event::Focus, 0}, {Event::Focus, 1}}) == MatrixRunning);
    }
    if (pilot) {
        auto& player = *g_MatrixMap->GetPlayerSide();
        for (auto* item = CMatrixMapStatic::GetFirstLogic(); item; item = item->GetNextLogic())
            if (item->IsLiveRobot() && item->GetSide() != player.m_Id)
                CHECK(!item->AsRobot()->GetBigTexture() && !item->AsRobot()->GetMedTexture());
        auto* robot = CMatrixMapStatic::GetFirstLogic();
        while (robot && (!robot->IsLiveRobot() || robot->GetSide() != player.m_Id))
            robot = robot->GetNextLogic();
        CHECK(robot);
        auto& camera = g_MatrixMap->m_Camera;
        const auto center = robot->GetGeoCenter();
        camera.SetXYStrategy({center.x, center.y});
        CHECK(step(20, {}) == MatrixRunning);
        draw();
        const auto point = camera.Project(robot->GetGeoCenter(), g_MatrixMap->GetIdentityMatrix());
        const int x = int(point.x), y = int(point.y);
        // Shift-removing the first portrait must keep the middle robot selected.
        auto* selection = player.GetCurSelGroup();
        for (auto* item = robot; item && selection->GetObjectsCnt() < 3; item = item->GetNextLogic())
            if (item->IsLiveRobot() && item->GetSide() == player.m_Id) selection->AddObject(item, -4);
        CHECK(selection->GetObjectsCnt() == 3);
        player.CreateGroupFromCurrent();
        player.Select(GROUP, nullptr);
        player.SetCurSelNum(1);
        auto* selected = player.GetCurSelObject();
        player.RemoveObjectFromSelectedGroup(robot);
        CHECK(player.GetCurGroup()->GetObjectsCnt() == 2 && player.GetCurSelObject() == selected);

        // Opening a menu must discard the unfinished world selection. A
        // confirmation also cancels a held finger on the underlying menu.
        CHECK(step(0, {{Event::ButtonDown, Key::MouseLeft, x - 45, y - 45},
                       {Event::Motion, 0, x + 45, y + 45}}) == MatrixRunning);
        CHECK(g_MatrixMap->m_Selection.Contains(robot));
        CHECK(press(Key::Escape) == MatrixRunning);
        CHECK(step(0, {{Event::ButtonUp, Key::MouseLeft, x + 45, y + 45}}) == MatrixRunning);
        CHECK(!player.GetCurGroup() && !g_MatrixMap->m_Selection.Active());
        auto* resume = g_IFaceList->m_Hints->m_FirstElement;
        while (resume && resume->m_strName != IF_HINTS_CONTINUE) resume = resume->m_NextElement;
        CHECK(resume && resume->GetVisibility());
        const int cx = int(resume->m_PosElInX + resume->m_xSize / 2);
        const int cy = int(resume->m_PosElInY + resume->m_ySize / 2);
        CHECK(step(0, {{Event::FingerDown, 0, cx, cy, 100, 1}}) == MatrixRunning);
        CHECK(press(Key::S) == MatrixRunning && press(Key::Escape) == MatrixRunning);
        CHECK(step(0, {{Event::FingerUp, 0, cx, cy, 200, 1}}) == MatrixRunning && g_MatrixMap->IsPaused());
        CHECK(step(0, {{Event::FingerDown, 0, cx, cy, 300, 1},
                       {Event::FingerUp, 0, cx, cy, 350, 1}}) == MatrixRunning && !g_MatrixMap->IsPaused());

        // A held drag across the SDL timestamp wrap must still commit the group.
        CHECK(step(0, {{Event::FingerDown, 0, x - 45, y - 45, 0xffffff00u, 1},
                       {Event::FingerMove, 0, x + 45, y + 45, 0xfffffff0u, 1}}) == MatrixRunning);
        CHECK(g_MatrixMap->m_Selection.Active() && g_MatrixMap->m_Selection.Contains(robot));
        draw();
        CHECK(step(0, {{Event::FingerUp, 0, x + 45, y + 45, 10, 1}}) == MatrixRunning);
        CHECK(!g_MatrixMap->m_Selection.Active() && player.GetCurGroup() && player.GetCurGroup()->FindObject(robot));
        CHECK(step(0, {{Event::FingerDown, 0, x, y, 30, 1},
                       {Event::FingerUp, 0, x, y, 46, 1}}) == MatrixRunning);
        CHECK(player.GetCurSelObject() == robot);
        CHECK(step(0, {{Event::FingerDown, 0, 675, 500, 60, 1},
                       {Event::FingerUp, 0, 675, 500, 85, 1}}) == MatrixRunning);
        const auto group = robot->AsRobot()->GetGroupLogic();
        CHECK(group >= 0 && player.m_PlayerGroup[group].Order() == mpo_MoveTo);
        CHECK(press(Key::Enter) == MatrixRunning);
        CHECK(player.IsRobotMode());
        draw();
        CHECK(step(20, {{Event::FingerDown, 0, 240, 480, 100, 1, 7, 1},
                        {Event::FingerMove, 0, 263, 445, 140, 1, 7, 1},
                        {Event::FingerDown, 0, 650, 275, 160, 1, 7, 2}}) == MatrixRunning);
        CHECK(Input::actionStrength(KA_UNIT_FORWARD) > 0 && Input::actionStrength(KA_UNIT_FORWARD) < 1);
        CHECK(Input::actionStrength(KA_UNIT_RIGHT) > 0 && Input::actionStrength(KA_UNIT_RIGHT) < 1);
        CHECK(Input::isKeyPressed(KA_FIRE));
        const auto before = robot->GetGeoCenter();
        for (int i = 0; i < 10; ++i) {
            CHECK(step(20, {}) == MatrixRunning);
            draw();
        }
        const auto travel = robot->GetGeoCenter() - before;
        CHECK(D3DXVec3Length(&travel) > 0 && robot->AsRobot()->FindOrderLikeThat(ROT_FIRE));
        CHECK(step(20, {{Event::FingerMove, 0, 240, 526, 410, 1, 7, 1},
                        {Event::FingerUp, 0, 667, 260, 440, 1, 7, 2}}) == MatrixRunning);
        CHECK(Input::actionStrength(KA_UNIT_BACKWARD) == 1 && !Input::isKeyPressed(KA_FIRE));
        CHECK(robot->AsRobot()->FindOrderLikeThat(ROT_MOVE_TO_BACK));
        CHECK(step(20, {{Event::KeyDown, Key::W}, {Event::FingerUp, 0, 240, 526, 480, 1, 7, 1}}) == MatrixRunning);
        CHECK(Input::isVKeyPressed(Key::W) && !Input::isKeyPressed(KA_UNIT_BACKWARD));
        CHECK(robot->AsRobot()->FindOrderLikeThat(ROT_MOVE_TO));
        CHECK(step(0, {{Event::FingerDown, 0, 650, 275, 500, 1}, {Event::Focus, 0}, {Event::Focus, 1}}) == MatrixRunning);
        CHECK(!Input::isVKeyPressed(Key::W) && !Input::isKeyPressed(KA_FIRE));
        // A high, inward grip still drives. Past the rim a shallow diagonal
        // keeps its direction instead of snapping both axes to full strength.
        CHECK(step(0, {{Event::FingerDown, 0, 450, 316, 600, 1.5f},
                       {Event::FingerMove, 0, 600, 241, 650, 1.5f}}) == MatrixRunning);
        CHECK(!Input::isKeyPressed(KA_FIRE) && Input::actionStrength(KA_UNIT_RIGHT) == 1);
        CHECK(Input::actionStrength(KA_UNIT_FORWARD) > 0 && Input::actionStrength(KA_UNIT_FORWARD) < 1);
        CHECK(step(0, {{Event::FingerUp, 0, 600, 241, 700, 1.5f}}) == MatrixRunning);
        CHECK(!Input::isKeyPressed(KA_UNIT_RIGHT) && !Input::isKeyPressed(KA_UNIT_FORWARD));
        CHECK(press(Key::Escape) == MatrixRunning && !player.IsArcadeMode());
    }
    int status = MatrixRunning;
    for (int i = 0; i < frames && status == MatrixRunning; ++i) {
        status = step(20, {});
        if (status == MatrixRunning) draw();
    }
    CHECK(g_MatrixMap->GetTime() > paused);
    if (expectedResult) {
        const auto key = [&](Key code) {
            CHECK(press(code) == MatrixRunning);
            draw();
        };
        CHECK(status == MatrixRunning);
        if (expectedResult == 1) {
            // Simulate mobile graphics context loss between two live frames.
            Device::reset();
            draw();
        }
        if (expectedResult == 4) {
            key(Key::Escape);
            key(Key::R);
            key(Key::Enter); // restart and return to the briefing
            key(Key::Enter);
            CHECK(step(20, {}) == MatrixRunning);
        }
        key(Key::Escape);
        key(expectedResult == 4 ? Key::S : Key::E);
        key(Key::Enter); // confirmation opens the statistics dialog
        CHECK(press(Key::Enter) == expectedResult);
    } else if (status == MatrixRunning) {
        CHECK(step(0, {{Event::Close, 0, 0, 0, 0, 0}}) == 0);
    }
    MatrixBattleStats stats{};
    if (matrix_session_end(owner.release(), &stats, &error) == MatrixFailure)
        throw std::runtime_error(error.message);
    CHECK(observed.images.empty() && observed.sounds.empty() && !observed.invalid);
    CHECK(stats.m_BuildRobot >= 0 && stats.m_KillRobot >= 0 && stats.m_BuildTurret >= 0 &&
          stats.m_KillTurret >= 0 && stats.m_KillBuilding >= 0);
    CHECK(renderErrors == 0);
    std::cerr << "Finished " << map << " (" << observed.texts << " text images, battle time " << stats.m_Time << " ms)\n";
}
}

int main(int argc, char** argv) {
    try {
        CHECK(argc >= 2 && argc <= 5);
        const auto initial = fs::current_path();
        Output output;
        Device device;
        const auto path = Matrix::IO::pathToUtf8(output.directory);
        auto language = Base::robotText(L"Rus");
        auto briefing = Base::robotText(L"321Брифинг");
        auto victory = Base::robotText(L"Победа");
        auto defeat = Base::robotText(L"Поражение");
        auto planet = Base::robotText(L"Планета");
        auto invalid = Base::robotText(L"MissingSessionTest.cmap");
        auto settings = MatrixBattleSettings::generate_default_settings();
        settings.m_ResolutionX = 1024;
        settings.m_ResolutionY = 768;
        MatrixBattleServices callbacks{createSound, destroySound, playSound, playing,
            setValue, setValue, text, freeText, progress, musicVolume, setMusicVolume};
        MatrixRenderTarget target{};
        target.device = &Device::host;
        target.generation = Device::host.generation;
        target.pass.swapchain.width = target.width = settings.m_ResolutionX;
        target.pass.swapchain.height = target.height = settings.m_ResolutionY;
        target.pass.swapchain.color_format = target.color = SG_PIXELFORMAT_RGBA8;
        target.pass.swapchain.depth_format = SG_PIXELFORMAT_DEPTH_STENCIL;
        target.pass.swapchain.sample_count = target.samples = 1;
        MatrixLaunch launch{MatrixSessionVersion, sizeof(MatrixLaunch), sizeof(settings), 721,
            argv[1], path.c_str(), invalid.c_str(), language.c_str(), briefing.c_str(), victory.c_str(),
            defeat.c_str(), planet.c_str(), &settings, &callbacks};
        MatrixDisplay sinks{&target, nullptr, screenshot, nullptr};
        if (argc > 2) {
            CHECK(argc != 5 || std::string(argv[4]) == "pilot");
            battle(launch, sinks, argv[2], argc >= 4 ? std::stoi(argv[3]) : 50, 0, argc == 5);
        } else {
            MatrixError error{};
            MatrixLaunch incompatible = launch;
            ++incompatible.version;
            CHECK(!matrix_session_begin(&incompatible, &sinks, &error) && error.message[0]);
            CHECK(!matrix_session_begin(&launch, &sinks, &error) && error.message[0]);
            CHECK(observed.images.empty() && observed.sounds.empty());

            // A callback can fail after numerous game and GPU resources have
            // been allocated. The partial load must release its host buffers
            // and leave the process ready for a second attempt.
            auto training = Base::robotText(L"training.cmap");
            launch.map = training.c_str();
            observed.rejectText = true;
            CHECK(!matrix_session_begin(&launch, &sinks, &error) && error.message[0]);
            CHECK(observed.texts > 0 && observed.images.empty() && observed.sounds.empty());
            CHECK(!observed.invalid);
            for (float limit : {.05f, .6f, .9f}) {
                observed = {};
                observed.cancelAt = limit;
                CHECK(!matrix_session_begin(&launch, &sinks, &error) && error.message[0]);
                CHECK(observed.progress >= limit && observed.progress < 1.f);
                CHECK(observed.images.empty() && observed.sounds.empty() && !observed.invalid);
            }
            battle(launch, sinks, "training.cmap", 40, 4);
            sinks.cursor = cursor;
            battle(launch, sinks, "Atoll.cmap", 40, 1);
        }
        CHECK(fs::current_path() == initial);
        return 0;
    } catch (const std::exception& e) {
        std::cerr << "Session test failed: " << e.what() << '\n';
        return 1;
    }
}
