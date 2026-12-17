// MatrixGame - SR2 Planetary battles engine
// Copyright (C) 2012, Elemental Games, Katauri Interactive, CHK-Games
// Licensed under GPLv2 or any later version; see LICENSE.
#include "SoundCatalog.hpp"
#include <MatrixPlatform/Text.hpp>
#include <array>
#include <algorithm>
#include <cmath>
#include <limits>
#include <stdexcept>

namespace Matrix::Audio {
namespace {
constexpr auto names = [] {
    std::array<std::wstring_view, S_COUNT> result{};
    result[S_BCLICK] = L"bclick";
    result[S_BENTER] = L"benter";
    result[S_BLEAVE] = L"bleave";
    result[S_MAP_PLUS] = L"map_plus";
    result[S_MAP_MINUS] = L"map_minus";
    result[S_PRESET_CLICK] = L"preset_click";
    result[S_BUILD_CLICK] = L"build_click";
    result[S_CANCEL_CLICK] = L"cancel_click";
    result[S_DOORS_OPEN] = L"base_doors_open";
    result[S_DOORS_CLOSE] = L"base_doors_close";
    result[S_DOORS_CLOSE_STOP] = L"base_doors_close_stop";
    result[S_PLATFORM_UP] = L"base_platform_up";
    result[S_PLATFORM_DOWN] = L"base_platform_down";
    result[S_PLATFORM_UP_STOP] = L"base_platform_up_stop";
    result[S_EXPLOSION_NORMAL] = L"expl_norm";
    result[S_EXPLOSION_MISSILE] = L"expl_missile";
    result[S_EXPLOSION_ROBOT_HIT] = L"expl_rh";
    result[S_EXPLOSION_LASER_HIT] = L"expl_lh";
    result[S_EXPLOSION_BUILDING_BOOM] = L"expl_bb";
    result[S_EXPLOSION_BUILDING_BOOM2] = L"expl_bb2";
    result[S_EXPLOSION_BUILDING_BOOM3] = L"expl_bb3";
    result[S_EXPLOSION_BUILDING_BOOM4] = L"expl_bb4";
    result[S_EXPLOSION_ROBOT_BOOM] = L"expl_rb";
    result[S_EXPLOSION_ROBOT_BOOM_SMALL] = L"expl_rbs";
    result[S_EXPLOSION_BIGBOOM] = L"expl_bigboom";
    result[S_EXPLOSION_OBJECT] = L"expl_obj";
    result[S_SPLASH] = L"splash";
    result[S_EF_START] = L"ef_start";
    result[S_EF_CONTINUE] = L"ef_cont";
    result[S_EF_END] = L"ef_end";
    result[S_FLYER_VINT_START] = L"fl_start";
    result[S_FLYER_VINT_CONTINUE] = L"fl_cont";
    result[S_WEAPON_PLASMA] = L"wplasma";
    result[S_WEAPON_VOLCANO] = L"wvolcano";
    result[S_WEAPON_HOMING_MISSILE] = L"wmissile";
    result[S_WEAPON_BOMB] = L"wbomb";
    result[S_WEAPON_FLAMETHROWER] = L"wflame";
    result[S_WEAPON_BIGBOOM] = L"wbigboom";
    result[S_WEAPON_LIGHTENING] = L"wlightening";
    result[S_WEAPON_LASER] = L"wlaser";
    result[S_WEAPON_GUN] = L"wgun";
    result[S_WEAPON_REPAIR] = L"wrepair";
    result[S_WEAPON_CANNON0] = L"wcannon0";
    result[S_WEAPON_CANNON1] = L"wcannon1";
    result[S_WEAPON_CANNON2] = L"wcannon2";
    result[S_WEAPON_CANNON3] = L"wcannon3";
    result[S_WEAPON_HIT_PLASMA] = L"whplasma";
    result[S_WEAPON_HIT_VOLCANO] = L"whvolcano";
    result[S_WEAPON_HIT_HOMING_MISSILE] = L"whmissile";
    result[S_WEAPON_HIT_BOMB] = L"whbomb";
    result[S_WEAPON_HIT_FLAMETHROWER] = L"whflame";
    result[S_WEAPON_HIT_BIGBOOM] = L"whbigboom";
    result[S_WEAPON_HIT_LIGHTENING] = L"whlightening";
    result[S_WEAPON_HIT_LASER] = L"whlaser";
    result[S_WEAPON_HIT_GUN] = L"whgun";
    result[S_WEAPON_HIT_REPAIR] = L"whrepair";
    result[S_WEAPON_HIT_ABLAZE] = L"whablaze";
    result[S_WEAPON_HIT_SHORTED] = L"whshorted";
    result[S_WEAPON_HIT_DEBRIS] = L"whdebris";
    result[S_WEAPON_HIT_CANNON0] = L"whcannon0";
    result[S_WEAPON_HIT_CANNON1] = L"whcannon1";
    result[S_WEAPON_HIT_CANNON2] = L"whcannon2";
    result[S_WEAPON_HIT_CANNON3] = L"whcannon3";
    result[S_ROBOT_BUILD_END] = L"r_build_e";
    result[S_ROBOT_BUILD_END_ALT] = L"r_build_ea";
    result[S_TURRET_BUILD_START] = L"t_build_s";
    result[S_TURRET_BUILD_0] = L"t_build_0";
    result[S_TURRET_BUILD_1] = L"t_build_1";
    result[S_TURRET_BUILD_2] = L"t_build_2";
    result[S_TURRET_BUILD_3] = L"t_build_3";
    result[S_FLYER_BUILD_END] = L"f_build_e";
    result[S_FLYER_BUILD_END_ALT] = L"f_build_ea";
    result[S_YES_SIR_1] = L"s_yes_1";
    result[S_YES_SIR_2] = L"s_yes_2";
    result[S_YES_SIR_3] = L"s_yes_3";
    result[S_YES_SIR_4] = L"s_yes_4";
    result[S_YES_SIR_5] = L"s_yes_5";
    result[S_SELECTION_1] = L"s_selection_1";
    result[S_SELECTION_2] = L"s_selection_2";
    result[S_SELECTION_3] = L"s_selection_3";
    result[S_SELECTION_4] = L"s_selection_4";
    result[S_SELECTION_5] = L"s_selection_5";
    result[S_SELECTION_6] = L"s_selection_6";
    result[S_SELECTION_7] = L"s_selection_7";
    result[S_BUILDING_SEL] = L"s_building_sel";
    result[S_BASE_SEL] = L"s_base_sel";
    result[S_CHASSIS_PNEUMATIC_LOOP] = L"s_chassis_pneumatic_l";
    result[S_CHASSIS_WHEEL_LOOP] = L"s_chassis_wheel_l";
    result[S_CHASSIS_TRACK_LOOP] = L"s_chassis_track_l";
    result[S_CHASSIS_HOVERCRAFT_LOOP] = L"s_chassis_hovercraft_l";
    result[S_CHASSIS_ANTIGRAVITY_LOOP] = L"s_chassis_antigravity_l";
    result[S_HULL_BIREX] = L"s_hull_passive";
    result[S_HULL_DIPLOID] = L"s_hull_active";
    result[S_HULL_PARAGON] = L"s_hull_fireproof";
    result[S_HULL_TRIDENT] = L"s_hull_plasmic";
    result[S_HULL_FULLSTACK] = L"s_hull_nuclear";
    result[S_HULL_MONOSTACK] = L"s_hull_6";
    result[S_MAINTENANCE] = L"s_maintenance";
    result[S_MAINTENANCE_ON] = L"s_maintenance_on";
    result[S_RESINCOME] = L"s_resincome";
    result[S_SIDE_UNDER_ATTACK_1] = L"s_side_attacked_1";
    result[S_SIDE_UNDER_ATTACK_2] = L"s_side_attacked_2";
    result[S_SIDE_UNDER_ATTACK_3] = L"s_side_attacked_3";
    result[S_ENEMY_BASE_CAPTURED] = L"s_eb_cap";
    result[S_ENEMY_FACTORY_CAPTURED] = L"s_ef_cap";
    result[S_PLAYER_BASE_CAPTURED] = L"s_pb_cap";
    result[S_PLAYER_FACTORY_CAPTURED] = L"s_pf_cap";
    result[S_BASE_KILLED] = L"s_base_dead";
    result[S_FACTORY_KILLED] = L"s_fa_dead";
    result[S_BUILDING_KILLED] = L"s_building_dead";
    result[S_ORDER_INPROGRESS1] = L"s_ord_inprogress1";
    result[S_ORDER_INPROGRESS2] = L"s_ord_inprogress2";
    result[S_ORDER_ACCEPT] = L"s_ord_accept";
    result[S_ORDER_ATTACK] = L"s_ord_attack";
    result[S_ORDER_CAPTURE] = L"s_ord_capture";
    result[S_ORDER_CAPTURE_PUSH] = L"s_ord_capture_push";
    result[S_ORDER_REPAIR] = L"s_ord_repair";
    result[S_ORDER_AUTO_ATTACK] = L"s_orda_attack";
    result[S_ORDER_AUTO_CAPTURE] = L"s_orda_capture";
    result[S_ORDER_AUTO_DEFENCE] = L"s_orda_defence";
    result[S_TERRON_PAIN1] = L"s_terron_pain1";
    result[S_TERRON_PAIN2] = L"s_terron_pain2";
    result[S_TERRON_PAIN3] = L"s_terron_pain3";
    result[S_TERRON_PAIN4] = L"s_terron_pain4";
    result[S_TERRON_KILLED] = L"s_terron_killed";
    result[S_ORDER_CAPTURE_FUCK_OFF] = L"s_ord_capoff";
    result[S_ROBOT_UPAL] = L"s_upal";
    result[S_CANTBE] = L"s_cantbe";
    result[S_SPECIAL_SLOT] = L"";
    return result;
}();
static_assert([] { for (int i = 0; i < S_SPECIAL_SLOT; ++i) if (names[i].empty()) return false; return true; }());
SoundDefinition parse(const Base::CBlockPar& block) {
    SoundDefinition result;
    result.path = block.ParGet(L"path");
    const auto pair = [&](const wchar_t* name, float& first, float& second) {
        if (block.ParCount(name)) {
            first = static_cast<float>(block.ParGet(name).GetStrPar(0, L",").GetDouble());
            second = static_cast<float>(block.ParGet(name).GetStrPar(1, L",").GetDouble());
        }
    };
    pair(L"pan", result.pan0, result.pan1);
    pair(L"vol", result.volume0, result.volume1);
    pair(L"ttl", result.ttl, result.fade);
    if (block.ParCount(L"attn")) result.attenuation = static_cast<float>(.002 * block.ParGet(L"attn").GetDouble());
    if (block.ParCount(L"looped")) result.loop = block.ParGet(L"looped").GetInt() != 0;
    if (!std::isfinite(result.pan0) || !std::isfinite(result.pan1) ||
        !std::isfinite(result.volume0) || !std::isfinite(result.volume1) ||
        !std::isfinite(result.attenuation) || result.attenuation < 0 ||
        !std::isfinite(result.ttl) || result.ttl < 0 || !std::isfinite(result.fade) || result.fade < 0)
        throw std::invalid_argument("Invalid sound levels or timing");
    return result;
}
}
float SoundDefinition::maxDistanceSquared() const noexcept {
    // Preserve the radius used by the game's existing distance culling.
    const double radius = attenuation == 0 ? 1E15 : 1.0 / attenuation;
    return static_cast<float>(std::min(radius * radius, double(std::numeric_limits<float>::max())));
}
SoundCatalog::SoundCatalog(const Base::CBlockPar& sounds) {
    for (int i = 0; i < sounds.BlockCount(); ++i) {
        const std::wstring name = sounds.BlockGetName(i);
        // The legacy block lookup uses the first matching definition.
        if (!definitions_.contains(name)) definitions_.emplace(name, parse(*sounds.BlockGet(i)));
    }
}
std::wstring_view SoundCatalog::name(ESound id) {
    if (id < 0 || id >= S_COUNT) throw std::out_of_range("Invalid game sound identifier");
    return names[id];
}
const SoundDefinition& SoundCatalog::get(ESound id) const { return get(name(id)); }
const SoundDefinition& SoundCatalog::get(std::wstring_view name) const {
    auto found = definitions_.find(name);
    if (found == definitions_.end()) found = definitions_.find(L"dummy");
    if (found == definitions_.end()) throw std::runtime_error("Missing sound and dummy definition: " + Text::toUtf8(name));
    return found->second;
}
}
