// MatrixGame - SR2 Planetary battles engine
// Copyright (C) 2012, Elemental Games, Katauri Interactive, CHK-Games
// Licensed under GPLv2 or any later version
// Refer to the LICENSE file included

#pragma once

class CMatrixEffectBillboard : public CMatrixEffect {
protected:
    CTextureManaged *m_Tex;
    DWORD m_Color;
    DWORD m_Color1;
    DWORD m_Color2;
    float m_TTL;
    float m_Delay;
    float _m_TTL;
    float m_Radius1;
    float m_Radius2;

    D3DXMATRIX m_Mat;
    D3DXVECTOR3 m_Dir;

    ADD_TAKT m_AddTaktHandler;

    CMatrixEffectBillboard(void){};  // does nothing
    CMatrixEffectBillboard(const D3DXVECTOR3 &pos, float radius1, float radius2, DWORD c1, DWORD c2, float ttl,
                           float delay, const wchar *tex, const D3DXVECTOR3 &dir, ADD_TAKT addtakt = NULL);
    virtual ~CMatrixEffectBillboard();

    void UpdateData(void);

    void SetColor(DWORD color1, DWORD color2) {
        m_Color1 = color1;
        m_Color2 = color2;
        UpdateData();
    }
    // A group shares one texture and one blend mode. Quads stay in submission order.
    struct Batch {
        CTextureManaged *texture;
        bool started = false;

        void Add(const D3DXMATRIX &m, DWORD color);
        void Draw(bool additive = false);
    };
    static void DrawGroup(const CMatrixEffectBillboard *group, int count);

public:
    void SetColor(DWORD color) { m_Color = color; }

    void SetPos(const D3DXVECTOR3 &pos) {
        m_Mat._41 = pos.x;
        m_Mat._42 = pos.y;
        m_Mat._43 = pos.z;
    }

    friend class CMatrixEffect;
    friend class CMatrixEffectZahvat;
    friend class CMatrixEffectDust;
    friend class CMatrixEffectMoveto;

    virtual void BeforeDraw(void) override {
        DTRACE();
        m_Tex->Preload();
    };
    virtual void Draw(void) const override;
    virtual void Takt(float step) override;
    virtual void Release(void) override;

    virtual int Priority(void) override;
};

class CMatrixEffectBillboardLine : public CMatrixEffect {
protected:
    DWORD m_Color1;
    DWORD m_Color2;
    float _m_TTL;
    float m_TTL;

    CBillboardLine m_Bl;

    // bool    zzz;

    CMatrixEffectBillboardLine(const D3DXVECTOR3 &pos0, const D3DXVECTOR3 &pos1, float width, DWORD c1, DWORD c2,
                               float ttl, CTextureManaged *tex);
    virtual ~CMatrixEffectBillboardLine();

public:
    friend class CMatrixEffect;

    virtual void BeforeDraw(void) override {};
    virtual void Draw(void) const override;
    virtual void Takt(float step) override;
    virtual void Release(void) override;

    virtual int Priority(void) override;
};

#define BBS_TTL     2000
#define BBS_FADE    0.7f
#define BBS_SPEED   0.02f
#define BBS_DX      6
#define BBS_ICON_DX 12

class CMatrixEffectBillboardScore : public CMatrixEffect {
    struct SBB {
        CBillboard bb;
        float disp;
    };

    SBB *m_bbs;
    int m_bbs_count;

    D3DXVECTOR3 m_Pos;
    float m_TTL;
    DWORD m_Color;

    CMatrixEffectBillboardScore(const wchar *n, const D3DXVECTOR3 &pos, DWORD color);

public:
    ~CMatrixEffectBillboardScore();

    friend class CMatrixEffect;

    virtual void BeforeDraw(void) override {};
    virtual void Draw(void) const override;
    virtual void Takt(float step) override;
    virtual void Release(void) override;

    virtual int Priority(void) override { return MAX_EFFECT_PRIORITY; };
};