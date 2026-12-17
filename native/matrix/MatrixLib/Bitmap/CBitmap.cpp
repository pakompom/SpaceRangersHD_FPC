// MatrixGame - SR2 Planetary battles engine
// Copyright (C) 2012, Elemental Games, Katauri Interactive, CHK-Games
// Licensed under GPLv2 or any later version
// Refer to the LICENSE file included

#include "CBitmap.hpp"
#include "FilePNG.hpp"

#include "CFile.hpp"
#include "CHeap.hpp"

#include <MatrixPlatform/Binary.hpp>
#include <limits>

#include <algorithm>
#include <cmath>
#include <cstdint>
#include <cstring>
#include <span>

#define BMF_USER        0
#define BMF_FLAT        1
#define BMF_PALATE      2
#define BMF_FLAT_PALATE 3  // Alpha in data

CBitmap::CBitmap()
{
    m_Pos.x = 0;
    m_Pos.y = 0;
    m_Size.x = 0;
    m_Size.y = 0;

    m_Format = BMF_USER;
    m_BytePP = 0;
    m_BitPP = 0;
    m_MColor[0] = 0;
    m_MColor[1] = 0;
    m_MColor[2] = 0;
    m_MColor[3] = 0;

    m_Data = NULL;
    m_Pitch = 0;
    m_DataExt = false;

    m_AddData[0] = 0;
    m_AddData[1] = 0;
    m_AddData[2] = 0;
    m_AddData[3] = 0;
    m_AddDataExt[0] = false;
    m_AddDataExt[1] = false;
    m_AddDataExt[2] = false;
    m_AddDataExt[3] = false;
    m_AddDataVal[0] = 0;
    m_AddDataVal[1] = 0;
    m_AddDataVal[2] = 0;
    m_AddDataVal[3] = 0;
}

CBitmap::~CBitmap() {
    Clear();
}

void CBitmap::CreateRGB(int lenx, int leny)
{
    Clear();
    m_Size.x = lenx;
    m_Size.y = leny;
    m_Pitch = lenx * 3;
    m_Format = BMF_FLAT;
    m_BytePP = 3;
    m_BitPP = 24;
    m_MColor[0] = 0x000000ff;
    m_MColor[1] = 0x0000ff00;
    m_MColor[2] = 0x00ff0000;
    AllocData();
}

void CBitmap::CreateRGBA(int lenx, int leny, int pitch, void* data)
{
    Clear();
    m_Size.x = lenx;
    m_Size.y = leny;
    m_Pitch = std::max(pitch, lenx * 4);
    m_Format = BMF_FLAT;
    m_BytePP = 4;
    m_BitPP = 32;
    m_MColor[0] = 0x000000ff;
    m_MColor[1] = 0x0000ff00;
    m_MColor[2] = 0x00ff0000;
    m_MColor[3] = 0xff000000;

    if (data)
    {
        m_Data = data;
        m_DataExt = true;
    }
    else
    {
        AllocData();
    }
}

void CBitmap::Clear() {
    m_Pos.x = 0;
    m_Pos.y = 0;
    m_Size.x = 0;
    m_Size.y = 0;

    m_Format = BMF_USER;
    m_BytePP = 0;
    m_BitPP = 0;
    m_MColor[0] = 0;
    m_MColor[1] = 0;
    m_MColor[2] = 0;
    m_MColor[3] = 0;

    if (m_Data != NULL && !m_DataExt)
        HFree(m_Data, nullptr);
    m_Data = NULL;
    m_Pitch = 0;
    m_DataExt = false;

    for (int i = 0; i < 4; i++) {
        if (m_AddData[i] != NULL && !m_AddDataExt[i])
            HFree(m_AddData[i], nullptr);
        m_AddData[i] = NULL;
        m_AddDataExt[i] = false;
        m_AddDataVal[i] = 0;
    }
}

void CBitmap::CreatePalate(int lenx, int leny, int palcnt) {
    Clear();

    m_Size.x = lenx;
    m_Size.y = leny;

    m_Format = BMF_PALATE;
    m_BytePP = 1;
    m_BitPP = 8;
    m_MColor[0] = 0x0ff;
    m_Pitch = lenx;
    m_Data = HAlloc(m_Pitch * m_Size.y, nullptr);
    m_AddData[0] = HAlloc(palcnt * 4, nullptr);
    m_AddDataVal[0] = palcnt;
}

void CBitmap::CreateGrayscale(int lenx, int leny) {
    Clear();

    m_Size.x = lenx;
    m_Size.y = leny;

    m_Format = BMF_FLAT;
    m_BytePP = 1;
    m_BitPP = 8;
    m_MColor[0] = 0x0ff;
    m_Pitch = lenx;
    m_Data = HAlloc(m_Pitch * m_Size.y, nullptr);
}

void CBitmap::AllocData() {
    m_Data = HAllocEx(m_Data, m_Pitch * m_Size.y, nullptr);
}

void BuildByMask(uint32_t m, uint32_t *s, uint32_t *cb, uint32_t *c) {
    *s = 0;   // бит до начала
    *cb = 0;  // бит в цвете
    *c = 0;   // кол-во цветов
    if (m) {
        for (; !(m & 1); (*s)++, m >>= 1)
            ;
        for (; m & 1; (*cb)++, m >>= 1)
            ;
        *c = 1 << (*cb);
    }
}

#ifdef _MSC_VER
#pragma warning(disable : 4731)
#endif
void CBitmap::Make2xSmaller()
{
    DTRACE();

    uint8_t *des = (uint8_t *)m_Data;
    uint8_t *sou = (uint8_t *)m_Data;

    m_Size.x /= 2;
    m_Size.y /= 2;

    if (m_BytePP == 1) {
        int y = m_Size.y;
        do {
            int x = m_Size.x;
            do {
                int c = *sou;
                c += *(sou + 1);
                c += *(sou + m_Pitch);
                c += *(sou + m_Pitch + 1);
                sou += 2;
                *des++ = (uint8_t)(c >> 2);
            }
            while (--x > 0);
            sou += m_Pitch;
        }
        while (--y > 0);
    }
    else if (m_BytePP == 2) {
        ERROR_E;
    }
    else if (m_BytePP == 3) {
        int y = m_Size.y;
        do {
            int x = m_Size.x;
            do {
                int b0 = *(sou + 0);
                int b1 = *(sou + 1);
                int b2 = *(sou + 2);

                b0 += *(sou + 3);
                b1 += *(sou + 4);
                b2 += *(sou + 5);

                b0 += *(sou + 0 + m_Pitch);
                b1 += *(sou + 1 + m_Pitch);
                b2 += *(sou + 2 + m_Pitch);

                b0 += *(sou + 3 + m_Pitch);
                b1 += *(sou + 4 + m_Pitch);
                b2 += *(sou + 5 + m_Pitch);

                *(des + 0) = (uint8_t)(b0 >> 2);
                *(des + 1) = (uint8_t)(b1 >> 2);
                *(des + 2) = (uint8_t)(b2 >> 2);
                sou += 6;
                des += 3;
            }
            while (--x > 0);
            sou += m_Pitch;
        }
        while (--y > 0);
    }
    else if (m_BytePP == 4)
    {
        for (int y = 0; y < m_Size.y; ++y)
        {
            for (int x = 0; x < m_Size.x; ++x)
            {
                uint8_t* pix1 = sou;
                uint8_t* pix2 = sou + 4;
                uint8_t* pix3 = sou + m_Pitch;
                uint8_t* pix4 = sou + m_Pitch + 4;

                des[0] = (pix1[0] + pix2[0] + pix3[0] + pix4[0]) / 4;
                des[1] = (pix1[1] + pix2[1] + pix3[1] + pix4[1]) / 4;
                des[2] = (pix1[2] + pix2[2] + pix3[2] + pix4[2]) / 4;
                des[3] = (pix1[3] + pix2[3] + pix3[3] + pix4[3]) / 4;

                sou += 8;
                des += 4;
            }

            sou += m_Pitch;
        }
    }

    m_Pitch /= 2;
    m_Data = HReAlloc(m_Data, m_Pitch * m_Size.y, nullptr);
}

void CBitmap::Make2xSmaller(const Base::CPoint &lu, const Base::CPoint &size, CBitmap &des_bitmap) const {
    DTRACE();

    if (m_BytePP == 2)
        ERROR_E;

    int newx = size.x / 2;
    int newy = size.y / 2;

    if (des_bitmap.SizeX() != newx || des_bitmap.SizeY() != newy || des_bitmap.m_BytePP != m_BytePP) {
        if (m_BytePP == 1)
            des_bitmap.CreateGrayscale(newx, newy);
        else if (m_BytePP == 3)
            des_bitmap.CreateRGB(newx, newy);
        else if (m_BytePP == 4)
            des_bitmap.CreateRGBA(newx, newy);
    }

    uint8_t *des = (uint8_t *)des_bitmap.m_Data;
    uint8_t *sou = (uint8_t *)m_Data + lu.x * m_BytePP + m_Pitch * lu.y;

    int desnl = des_bitmap.m_Pitch - newx * m_BytePP;
    int sounl = m_Pitch - size.x * m_BytePP;

    if (m_BytePP == 1) {
        for (int y = lu.y; y < (lu.y + size.y); y += 2) {
            for (int x = lu.x; x < (lu.x + size.x); x += 2, ++des) {
                int b0 = *(sou + x + 0);

                b0 += *(sou + x + 1);

                b0 += *(sou + x + 0 + m_Pitch);

                b0 += *(sou + x + 1 + m_Pitch);

                *(des + 0) = (uint8_t)(b0 / 4);
            }

            sou += m_Pitch * 2;
        }
    }
    else if (m_BytePP == 3) {
        for (int y = 0; y < newy; y++, sou += m_Pitch + sounl, des += desnl) {
            for (int x = 0; x < newx; x++, des += 3, sou += 3 + 3) {
                int b0 = *(sou + 0);
                int b1 = *(sou + 1);
                int b2 = *(sou + 2);

                b0 += *(sou + 3);
                b1 += *(sou + 4);
                b2 += *(sou + 5);

                b0 += *(sou + 0 + m_Pitch);
                b1 += *(sou + 1 + m_Pitch);
                b2 += *(sou + 2 + m_Pitch);

                b0 += *(sou + 3 + m_Pitch);
                b1 += *(sou + 4 + m_Pitch);
                b2 += *(sou + 5 + m_Pitch);

                *(des + 0) = (uint8_t)(b0 >> 2);
                *(des + 1) = (uint8_t)(b1 >> 2);
                *(des + 2) = (uint8_t)(b2 >> 2);
            }
        }
    }
    else if (m_BytePP == 4)
    {
        for (int y = 0; y < newy; ++y)
        {
            for (int x = 0; x < newx; ++x)
            {
                uint8_t* pix1 = sou;
                uint8_t* pix2 = sou + 4;
                uint8_t* pix3 = sou + m_Pitch;
                uint8_t* pix4 = sou + m_Pitch + 4;

                des[0] = (pix1[0] + pix2[0] + pix3[0] + pix4[0]) / 4;
                des[1] = (pix1[1] + pix2[1] + pix3[1] + pix4[1]) / 4;
                des[2] = (pix1[2] + pix2[2] + pix3[2] + pix4[2]) / 4;
                des[3] = (pix1[3] + pix2[3] + pix3[3] + pix4[3]) / 4;

                sou += 8;
                des += 4;
            }

            sou += m_Pitch + sounl;
            des += desnl;
        }
    }
}
#ifdef _MSC_VER
#pragma warning(default : 4731)
#endif

void CBitmap::Tile(const Base::CPoint &pdes, const Base::CPoint &desize, const CBitmap &bmsou,
                   const Base::CPoint &spsou, const Base::CPoint &szsou) {
    Copy(pdes, szsou, bmsou, spsou);

    // filling by x

    int cx = szsou.x;
    while (cx < desize.x) {
        int w = std::min((desize.x - cx), cx);
        Copy(CPoint(pdes.x + cx, pdes.y), CPoint(w, szsou.y), *this, pdes);
        cx += w;
    }

    // filling by y

    int cy = szsou.y;
    while (cy < desize.y) {
        int h = std::min((desize.y - cy), cy);
        Copy(CPoint(pdes.x, pdes.y + cy), CPoint(desize.x, h), *this, pdes);
        cy += h;
    }
}

void CBitmap::Copy(const Base::CPoint &pdes, const Base::CPoint &size, const CBitmap &bmsou,
                   const Base::CPoint &spsou) {
    if (spsou.x < 0 || spsou.y < 0)
        return;
    if ((spsou.x + size.x) > bmsou.m_Size.x || (spsou.y + size.y) > bmsou.m_Size.y)
        return;

    if (pdes.x < 0 || pdes.y < 0)
        return;
    if ((pdes.x + size.x) > m_Size.x || (pdes.y + size.y) > m_Size.y)
        return;

    uint8_t *des = (uint8_t *)m_Data + m_BytePP * pdes.x + m_Pitch * pdes.y;
    uint8_t *sou = (uint8_t *)bmsou.m_Data + bmsou.m_BytePP * spsou.x + bmsou.m_Pitch * spsou.y;

    if (bmsou.m_Format != m_Format)
        return;
    if (size.x <= 0 || size.y <= 0)
        return;

    if (bmsou.m_BytePP == m_BytePP) {
        // Terrain atlases fill their seams by copying adjacent pixels in place.
        const bool backwards = m_Data == bmsou.m_Data && pdes.y > spsou.y;
        for (int i = 0; i < size.y; ++i) {
            const int y = backwards ? size.y - i - 1 : i;
            std::memmove(des + y * m_Pitch, sou + y * bmsou.m_Pitch, size.x * m_BytePP);
        }
    }
    else if (m_BytePP >= 3 && bmsou.m_BytePP >= 3) {
        // RGB pixels need not be word aligned, including the final one in a row.
        for (int y = 0; y < size.y; ++y) {
            auto *out = des + y * m_Pitch;
            const auto *in = sou + y * bmsou.m_Pitch;
            for (int x = 0; x < size.x; ++x, out += m_BytePP, in += bmsou.m_BytePP) {
                std::memcpy(out, in, 3);
                if (m_BytePP == 4)
                    out[3] = 255;
            }
        }
    }
}

void CBitmap::Fill(const Base::CPoint &pdes, const Base::CPoint &size, uint32_t color) {
    if (pdes.x < 0 || pdes.y < 0)
        return;
    if ((pdes.x + size.x) > m_Size.x || (pdes.y + size.y) > m_Size.y)
        return;

    uint8_t *des = (uint8_t *)m_Data + m_BytePP * pdes.x + m_Pitch * pdes.y;
    int desnl = m_Pitch - size.x * m_BytePP;
    int desnp = m_BytePP;

    if (m_BytePP < 1 || m_BytePP > 4)
        return;
    for (int y = 0; y < size.y; ++y, des += desnl) {
        for (int x = 0; x < size.x; ++x, des += desnp)
            std::memcpy(des, &color, m_BytePP);
    }
}

void CBitmap::MergeByMask(const Base::CPoint &pdes, const Base::CPoint &size, const CBitmap &bm1,
                          const Base::CPoint &sp1, const CBitmap &bm2, const Base::CPoint &sp2, const CBitmap &mask,
                          const Base::CPoint &spm) {
    if (sp1.x < 0 || sp1.y < 0)
        return;
    if ((sp1.x + size.x) > bm1.m_Size.x || (sp1.y + size.y) > bm1.m_Size.y)
        return;

    if (sp2.x < 0 || sp2.y < 0)
        return;
    if ((sp2.x + size.x) > bm2.m_Size.x || (sp2.y + size.y) > bm2.m_Size.y)
        return;

    if (pdes.x < 0 || pdes.y < 0)
        return;
    if ((pdes.x + size.x) > m_Size.x || (pdes.y + size.y) > m_Size.y)
        return;

    if (spm.x < 0 || spm.y < 0 || spm.x + size.x > mask.m_Size.x || spm.y + size.y > mask.m_Size.y)
        return;

    if (bm1.m_Format != bm2.m_Format)
        return;
    if (bm1.m_BytePP != bm2.m_BytePP)
        return;
    if (bm1.m_BitPP != bm2.m_BitPP)
        return;

    if (bm1.m_Format != m_Format)
        return;
    if (bm1.m_BytePP != m_BytePP)
        return;
    if (bm1.m_BitPP != m_BitPP)
        return;

    if (bm1.m_Format != BMF_FLAT)
        return;
    if (mask.m_BitPP < 8)
        return;

    uint8_t *des = (uint8_t *)m_Data + m_BytePP * pdes.x + m_Pitch * pdes.y;
    int desnl = m_Pitch - size.x * m_BytePP;

    uint8_t *sou1 = (uint8_t *)bm1.m_Data + bm1.m_BytePP * sp1.x + bm1.m_Pitch * sp1.y;
    int sou1nl = bm1.m_Pitch - size.x * bm1.m_BytePP;

    uint8_t *sou2 = (uint8_t *)bm2.m_Data + bm2.m_BytePP * sp2.x + bm2.m_Pitch * sp2.y;
    int sou2nl = bm2.m_Pitch - size.x * bm2.m_BytePP;

    uint8_t *m = (uint8_t *)mask.m_Data + mask.m_BytePP * spm.x + mask.m_Pitch * spm.y;
    int mnl = mask.m_Pitch - size.x * mask.m_BytePP;
    int mnp = mask.m_BytePP;

    for (int y = 0; y < size.y; y++, des += desnl, sou1 += sou1nl, sou2 += sou2nl, m += mnl) {
        for (int x = 0; x < size.x; x++, m += mnp) {
            for (int i = 0; i < bm1.m_BytePP; i++, des++, sou1++, sou2++) {
                if (*m == 0)
                    *des = *sou2;
                else if (*m == 255)
                    *des = *sou1;
                else
                    *des = uint8_t((uint32_t(*sou1) * (uint32_t(*m) << 8)) >> 16) +
                           uint8_t((uint32_t(*sou2) * (uint32_t(255 - *m) << 8)) >> 16);  // не совсем точная формула =(
            }
        }
    }
}

void CBitmap::SwapByte(const Base::CPoint &pos, const Base::CPoint &size, int n1, int n2) {
    if (n1 == n2)
        return;
    if (n1 < 0 || n1 >= m_BytePP)
        return;
    if (n2 < 0 || n2 >= m_BytePP)
        return;
    if (m_BytePP <= 1)
        return;

    uint8_t *buf = (uint8_t *)m_Data + m_BytePP * pos.x + m_Pitch * pos.y;
    int bufnl = m_Pitch - size.x * m_BytePP;
    int bufnp = m_BytePP;

    uint8_t zn;

    for (int y = 0; y < size.y; y++, buf += bufnl) {
        for (int x = 0; x < size.x; x++, buf += bufnp) {
            zn = *(buf + n1);
            *(buf + n1) = *(buf + n2);
            *(buf + n2) = zn;
        }
    }
}

void CBitmap::MergeWithAlpha(const Base::CPoint &pdes, const Base::CPoint &size, const CBitmap &bmsou,
                             const Base::CPoint &spsou) {
    if (spsou.x < 0 || spsou.y < 0)
        return;
    if ((spsou.x + size.x) > bmsou.m_Size.x || (spsou.y + size.y) > bmsou.m_Size.y)
        return;

    if (pdes.x < 0 || pdes.y < 0)
        return;
    if ((pdes.x + size.x) > m_Size.x || (pdes.y + size.y) > m_Size.y)
        return;

    uint8_t *des = (uint8_t *)m_Data + m_BytePP * pdes.x + m_Pitch * pdes.y;
    int desnl = m_Pitch - size.x * m_BytePP;
    int desnp = m_BytePP;

    uint8_t *sou = (uint8_t *)bmsou.m_Data + bmsou.m_BytePP * spsou.x + bmsou.m_Pitch * spsou.y;
    int sounl = bmsou.m_Pitch - size.x * bmsou.m_BytePP;
    int sounp = bmsou.m_BytePP;

    if (bmsou.m_Format != m_Format)
        return;
    //	if(bmsou.m_BytePP!=m_BytePP) return;
    //	if(bmsou.m_BitPP!=m_BitPP) return;
    if (m_BytePP != 3 && m_BytePP != 4)
        return;

    if (bmsou.m_Format != BMF_FLAT)
        return;
    if (bmsou.m_BytePP != 4)
        return;

    for (int y = 0; y < size.y; ++y, des += desnl, sou += sounl) {
        for (int x = 0; x < size.x; ++x, des += desnp, sou += sounp) {
            if (sou[3] == 0)
                continue;
            if (sou[3] == 255) {
                std::memcpy(des, sou, m_BytePP);
                continue;
            }
            // Keep the original float arithmetic and truncation for blended terrain.
            const float alpha = float(sou[3]) / 255.0f;
            for (int i = 0; i < 3; ++i)
                des[i] = static_cast<uint8_t>(float(sou[i]) * alpha + float(des[i]) * (1.0f - alpha));
            if (m_BytePP == 4)
                des[3] = static_cast<uint8_t>(des[3] + float(255 - des[3]) * alpha);
        }
    }
}

void CBitmap::FlipY()
{
    auto data = (uint8_t*)m_Data;

    size_t y_first = 0;
    size_t y_last = m_Size.y - 1;
    while(y_first < y_last)
    {
        std::span first{data + m_Pitch * y_first, data + m_Pitch * (y_first + 1)};
        std::span second{data + m_Pitch * y_last, data + m_Pitch * (y_last + 1)};
        std::swap_ranges(first.begin(), first.end(), second.begin());
        ++y_first;
        --y_last;
    }
}

void CBitmap::Create16(int lenx, int leny)
{
    Clear();
    m_Size.x = lenx;
    m_Size.y = leny;
    m_Pitch = lenx * 2;
    m_Format = BMF_FLAT;
    m_BytePP = 2;
    m_BitPP = 16;
    m_MColor[0] = 0x0000f800;
    m_MColor[1] = 0x000007e0;
    m_MColor[2] = 0x0000001f;
    AllocData();
}

void CBitmap::SaveInBMP(Base::CBuf &buf) const {
    if ((m_Format != BMF_FLAT && m_Format != BMF_PALATE) ||
        (m_BytePP != 1 && m_BytePP != 3 && m_BytePP != 4)) ERROR_S(L"Unsupported BMP format");
    const std::uint32_t lPitch = (std::uint32_t(m_BytePP * m_Size.x) + 3u) & ~3u;
    const std::uint32_t offset = 54 + (m_Format == BMF_PALATE ? m_AddDataVal[0] * 4 : 0);
    buf.Clear();
    buf.Add<std::uint16_t>(0x4d42);
    buf.Add<std::uint32_t>(offset + lPitch * m_Size.y);
    buf.Add<std::uint32_t>(0);
    buf.Add<std::uint32_t>(offset);
    buf.Add<std::uint32_t>(40);
    buf.Add<std::int32_t>(m_Size.x); buf.Add<std::int32_t>(m_Size.y);
    buf.Add<std::uint16_t>(1); buf.Add<std::uint16_t>(m_BitPP);
    buf.Add<std::uint32_t>(0); buf.Add<std::uint32_t>(lPitch * m_Size.y);
    buf.Add<std::uint32_t>(0); buf.Add<std::uint32_t>(0);
    buf.Add<std::uint32_t>(m_Format == BMF_PALATE ? m_AddDataVal[0] : 0);
    buf.Add<std::uint32_t>(0);

    if (m_Format == BMF_PALATE) {
        buf.Add(m_AddData[0], m_AddDataVal[0] * 4);
    }

    uint8_t *sou = (uint8_t *)m_Data + (m_Size.y - 1) * m_Pitch;

    // if((m_BytePP==3 || m_BytePP==4) && m_MColor[0]==0x0ff && m_MColor[1]==0x0ff00 && m_MColor[2]==0x0ff0000)
    // SwapByte(CPoint(0,0),m_Size,0,2);

    const uint32_t len = m_BytePP * m_Size.x;
    if (m_MColor[0] == 0x0ff && m_MColor[1] == 0x0ff00 && m_MColor[2] == 0x0ff0000) {
        if (m_BytePP == 3) {
            for (int y = 0; y < m_Size.y; y++, sou -= m_Pitch) {
                uint8_t *sb = (uint8_t *)sou;
                buf.Expand(len);
                uint8_t *db = ((uint8_t *)buf.Get()) + buf.Pointer();
                buf.Pointer(buf.Pointer() + len);
                uint8_t *de = db + len;

                for (; db < de; db += 3, sb += 3) {
                    *(db + 2) = *(sb + 0);
                    *(db + 1) = *(sb + 1);
                    *(db + 0) = *(sb + 2);
                }

                if (len < lPitch)
                    buf.ByteLoop(0, lPitch - len);
            }
        }
        else if (m_BytePP == 4) {
            for (int y = 0; y < m_Size.y; y++, sou -= m_Pitch) {
                uint8_t *sb = (uint8_t *)sou;
                buf.Expand(len);
                uint8_t *db = ((uint8_t *)buf.Get()) + buf.Pointer();
                buf.Pointer(buf.Pointer() + len);
                uint8_t *de = db + len;

                for (; db < de; db += 4, sb += 4) {
                    *(db + 2) = *(sb + 0);
                    *(db + 1) = *(sb + 1);
                    *(db + 0) = *(sb + 2);
                    *(db + 3) = *(sb + 3);
                }

                if (len < lPitch)
                    buf.ByteLoop(0, lPitch - len);
            }
        }
        else
            goto oformat;
    }
    else {
    oformat:
        for (int y = 0; y < m_Size.y; y++, sou -= m_Pitch) {
            buf.Add(sou, len);
            if (len < lPitch)
                buf.ByteLoop(0, lPitch - len);
        }
    }

    // if((m_BytePP==3 || m_BytePP==4) && m_MColor[0]==0x0ff && m_MColor[1]==0x0ff00 && m_MColor[2]==0x0ff0000)
    // SwapByte(CPoint(0,0),m_Size,0,2);
}

void CBitmap::SaveInBMP(const std::wstring_view filename) const {
    CBuf buf;
    SaveInBMP(buf);
    buf.SaveInFile(std::wstring{filename});
}

void CBitmap::SaveInDDSUncompressed(Base::CBuf& buf) const {
    if (m_BytePP != 3 && m_BytePP != 4) ERROR_S(L"Unsupported DDS format");
    // DDS_HEADER is always 124 bytes, irrespective of DDSURFACEDESC2's pointer ABI.
    buf.Clear(); buf.Expand(128);
    auto header = std::span(buf.Buff<std::uint8_t>(), std::size_t(128));
    std::fill(header.begin(), header.end(), 0);
    const auto put = [&](std::size_t at, std::uint32_t value) { Matrix::Binary::putLittle(header, at, value); };
    put(0, 0x20534444); put(4, 124); put(8, 0x100f); // caps, dimensions, pitch, pixel format
    put(12, m_Size.y); put(16, m_Size.x); put(20, m_Size.x * m_BytePP);
    put(76, 32); put(80, 0x40 | (m_BytePP == 4 ? 1 : 0));
    put(88, m_BitPP); put(92, 0x00ff0000); put(96, 0x0000ff00); put(100, 0x000000ff);
    put(104, m_BytePP == 4 ? 0xff000000 : 0); put(108, 0x1000);
    buf.Pointer(128);
    for (int y = 0; y < m_Size.y; ++y) {
        const auto* row = Data() + std::size_t(y) * m_Pitch;
        for (int x = 0; x < m_Size.x; ++x) {
            const auto* pixel = row + x * m_BytePP;
            buf.Add<std::uint8_t>(pixel[2]); buf.Add<std::uint8_t>(pixel[1]); buf.Add<std::uint8_t>(pixel[0]);
            if (m_BytePP == 4) buf.Add<std::uint8_t>(pixel[3]);
        }
    }
}

bool CBitmap::LoadFromPNG(void *buf, int buflen) {
    Clear();
    if (buflen <= 0) return false;

    uint32_t lenx, leny, countcolor, format;

    uintptr_t id = FilePNG::ReadStart_Buf(buf, buflen, &lenx, &leny, &countcolor, &format);
    if (id == 0)
        return false;

    try {
        if (format == 1) CreateGrayscale(lenx, leny);
        else if (format == 2) CreateRGB(lenx, leny);
        else if (format == 3) CreateRGBA(lenx, leny);
        else ERROR_E;
    } catch (...) {
        FilePNG::ReadCancel(id);
        throw;
    }

    if (!FilePNG::Read(id, m_Data, m_Pitch, (uint32_t*)m_AddData[0])) {
        Clear();
        return false;
    }

    return true;
}

bool CBitmap::LoadFromPNG(const std::wstring_view filename) {
    CBuf bytes; bytes.LoadFromFile(std::wstring(filename));
    if (bytes.Len() > INT32_MAX) return false;
    return LoadFromPNG(bytes.Get(), static_cast<int>(bytes.Len()));
}

int CBitmap::SaveInPNG(void *buf, int buflen) {
    if (m_Format != BMF_FLAT)
        return 0;
    if (m_Size.x <= 0 || m_Size.y <= 0)
        return 0;

    return FilePNG::Write(buf, buflen, m_Data, m_Pitch, m_Size.x, m_Size.y, m_BytePP, 0);
}

bool CBitmap::SaveInPNG(CBuf &buf) {
    // Query first so integer overflow and compressed output expansion cannot
    // leave a partially written CBuf or an incorrect logical length.
    const int size = SaveInPNG(nullptr, 0);
    if (size <= 0) { buf.Clear(); return false; }
    buf.Len(size);
    const int written = SaveInPNG(buf.Get(), size);
    if (written != size) { buf.Clear(); return false; }
    return true;
}

bool CBitmap::SaveInPNG(const std::wstring_view filename) {
    CBuf buf;
    if (!SaveInPNG(buf))
        return false;

    CFile file{std::wstring(filename)};
    file.Create();
    file.Write(buf.Get(), buf.Len());
    file.Close();

    return true;
}

#ifdef _WIN32
void WinBitmap::Clear()
{
    if (m_dc)
    {
        DeleteDC(m_dc);
        m_dc = nullptr;
    }
    if (m_handle)
    {
        DeleteObject(m_handle);
        m_handle = nullptr;
    }
}

void WinBitmap::Init()
{
    Clear();

    if (Format() != BMF_FLAT)
        return;

    BITMAPV4HEADER bmi;

    ZeroMemory(&bmi, sizeof(bmi));
    bmi.bV4Size = sizeof(bmi);
    bmi.bV4Width = SizeX();
    bmi.bV4Height = SizeY();
    bmi.bV4Planes = 1;
    bmi.bV4BitCount = (uint16_t)BitPP();
    if (BytePP() >= 3) {
        bmi.bV4V4Compression = BI_RGB;
        bmi.bV4SizeImage = 0;
    }
    else {
        bmi.bV4V4Compression = BI_BITFIELDS;
        bmi.bV4RedMask = 0x0000f800;
        bmi.bV4GreenMask = 0x000007e0;
        bmi.bV4BlueMask = 0x0000001f;
        bmi.bV4AlphaMask = 0;
        bmi.bV4SizeImage = SizeX() * SizeY() * BytePP();
    }

    HDC tdc = ::GetDC(0);

    void *pvBits;

    m_handle = CreateDIBSection(tdc, (BITMAPINFO *)&bmi, DIB_RGB_COLORS, &pvBits, 0, 0);
    if (m_handle == 0)
        ERROR_E;

    //  uint32_t lenLine=uint32_t(SizeX()*BytePP());

    if ((BytePP() == 3 || BytePP() == 4) && ColorMask(0) == 0x0ff && ColorMask(1) == 0x0ff00 && ColorMask(2) == 0x0ff0000)
        SwapByte(CPoint(0, 0), this->Size(), 0, 2);

    uint32_t ll = uint32_t(SizeX() * BytePP());
    uint32_t lls = (ll + 3) & (~3);
    uint8_t *bdes = (uint8_t *)(pvBits) + lls * uint32_t(SizeY() - 1);
    uint8_t *bsou = Data();
    for (int y = 0; y < SizeY(); y++) {
        CopyMemory(bdes, bsou, SizeX() * BytePP());
        bsou = bsou + ll;
        bdes = bdes - lls;
    }

    if ((BytePP() == 3 || BytePP() == 4) && ColorMask(0) == 0x0ff && ColorMask(1) == 0x0ff00 && ColorMask(2) == 0x0ff0000)
        SwapByte(CPoint(0, 0), this->Size(), 0, 2);

    m_dc = CreateCompatibleDC(tdc);
    if (m_dc == 0)
        ERROR_E;

    if (SelectObject(m_dc, m_handle) == 0)
        ERROR_E;

    ReleaseDC(0, tdc);
}

void WinBitmap::Save(bool save16as32)
{
    if (!m_dc || !m_handle)
        return;

    struct {
        struct {
            BITMAPV4HEADER bmiHeader;
        } bmi;
        uint32_t pal[256];
    } b;

    ZeroMemory(&b, sizeof(b));
    b.bmi.bmiHeader.bV4Size = sizeof(BITMAPINFOHEADER);
    if (GetDIBits(m_dc, m_handle, 0, 0, NULL, (LPBITMAPINFO)&b.bmi, DIB_RGB_COLORS) == 0)
        return;

    if (b.bmi.bmiHeader.bV4BitCount != 16 && b.bmi.bmiHeader.bV4BitCount != 24 && b.bmi.bmiHeader.bV4BitCount != 32)
        return;

    if (save16as32 && b.bmi.bmiHeader.bV4BitCount == 16) {
        b.bmi.bmiHeader.bV4BitCount = 32;
    }

    if (b.bmi.bmiHeader.bV4BitCount == 16)
        Create16(b.bmi.bmiHeader.bV4Width, b.bmi.bmiHeader.bV4Height);
    else if (b.bmi.bmiHeader.bV4BitCount == 24)
        CreateRGB(b.bmi.bmiHeader.bV4Width, b.bmi.bmiHeader.bV4Height);
    else if (b.bmi.bmiHeader.bV4BitCount == 32)
        CreateRGBA(b.bmi.bmiHeader.bV4Width, b.bmi.bmiHeader.bV4Height);
    Fill(CPoint(0, 0), Size(), 0);

    if (GetDIBits(m_dc, m_handle, 0, b.bmi.bmiHeader.bV4Height, Data(), (LPBITMAPINFO)&b.bmi,
                  DIB_RGB_COLORS) == 0)
        return;

    FlipY();
    if (b.bmi.bmiHeader.bV4BitCount == 24 || b.bmi.bmiHeader.bV4BitCount == 32)
        SwapByte(CPoint(0, 0), Size(), 0, 2);
}

#endif
