// MatrixGame - SR2 Planetary battles engine
// Licensed under GPLv2 or any later version

#pragma once

#include "../BattleHost.hpp"
#include "Render.hpp"

#include <limits>
#include <stdexcept>

namespace Text {

// Hold the host's pixels until the last composition pass. This object cannot
// be moved: the callback may use the image record itself as an owner token.
class Label {
    MatrixTextImage image_{};
    SMGDRangersInterface* owner_ = nullptr;

public:
    CBitmap bitmap;
    Label() = default;
    Label(const Label&) = delete;
    Label& operator=(const Label&) = delete;

    ~Label() {
        if (owner_) owner_->m_RangersTextClear(&image_);
    }

    void render(std::wstring_view text, std::wstring_view font, std::uint32_t color, int width, int height,
                int alignX, int alignY, int wrap, int offsetX, int offsetY, CRect clip) {
#ifndef MATRIX_HOSTED
        if (!g_RangersInterface) {
            Render(text, font, color, width, height, alignX, alignY, wrap, offsetX, offsetY, clip, bitmap);
            return;
        }
#endif
        if (owner_ || !g_RangersInterface || !g_RangersInterface->m_RangersText || !g_RangersInterface->m_RangersTextClear)
            throw std::logic_error("Invalid battle text service");
        const auto hostText = Base::robotText(text);
        const auto hostFont = Base::robotText(font);
#ifdef MATRIX_HOSTED
        const MatrixTextRect bounds{clip.left, clip.top, clip.right, clip.bottom};
#else
        auto& bounds = clip;
#endif
        owner_ = g_RangersInterface;
        owner_->m_RangersText(hostText.c_str(), hostFont.c_str(), color, width, height, alignX, alignY, wrap,
                              offsetX, offsetY, &bounds, &image_);
        if (!image_.m_Buf || image_.m_SizeX <= 0 || image_.m_SizeY <= 0 ||
            image_.m_Pitch > std::numeric_limits<int>::max() ||
            static_cast<unsigned>(image_.m_SizeX) > image_.m_Pitch / 4)
            throw std::runtime_error("Invalid label returned by host");
        bitmap.CreateRGBA(image_.m_SizeX, image_.m_SizeY, image_.m_Pitch, image_.m_Buf);
    }
};
} // namespace Text
