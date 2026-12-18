// MatrixGame - SR2 Planetary battles engine
// Copyright (C) 2012, Elemental Games, Katauri Interactive, CHK-Games
// Licensed under GPLv2 or any later version
// Refer to the LICENSE file included

#pragma once
#include <vector>

class CMatrixEffectLandscapeSpot;

void SpotTaktConstant(CMatrixEffectLandscapeSpot *spot, float takt);
void SpotTaktAlways(CMatrixEffectLandscapeSpot *spot, float takt);
void SpotTaktPlasmaHit(CMatrixEffectLandscapeSpot *spot, float takt);
void SpotTaktMoveTo(CMatrixEffectLandscapeSpot *spot, float takt);
void SpotTaktPointlight(CMatrixEffectLandscapeSpot *spot, float takt);
void SpotTaktVoronka(CMatrixEffectLandscapeSpot *spot, float takt);

typedef struct {
    D3DXVECTOR3 p;  // Vertex position
    float tu, tv;   // Vertex texture coordinates
} SLandscapeSpotVertex;

#define SPOT_ALTITUDE (0.7f)
#define SPOT_SIZE     (5.0f)

class CMatrixEffectLandscapeSpot : public CMatrixEffect {
    static CMatrixEffectLandscapeSpot *m_First;
    static CMatrixEffectLandscapeSpot *m_Last;

    CMatrixEffectLandscapeSpot *m_Next;
    CMatrixEffectLandscapeSpot *m_Prev;

    D3DXVECTOR3 m_BoundsMin{}, m_BoundsMax{};

    SSpotProperties *m_Props;
    CTextureManaged *m_Texture;

    float m_LifeTime;

    std::vector<SLandscapeSpotVertex> m_Vertices;
    std::vector<WORD> m_Indices;

    DWORD m_Color;

    void BuildLand(const D3DXVECTOR2 &pos, float angle, float scale);

    CMatrixEffectLandscapeSpot(const D3DXVECTOR2 &pos, float angle, float scale, ESpotType type = SPOT_CONSTANT);
    virtual ~CMatrixEffectLandscapeSpot();

#ifdef _DEBUG
    const char *_file;
    int _line;
#endif

    static void StaticInit(void) {
        m_First = NULL;
        m_Last = NULL;
    }

public:
    friend class CMatrixEffect;
    friend void SpotTaktConstant(CMatrixEffectLandscapeSpot *spot, float takt);
    friend void SpotTaktAlways(CMatrixEffectLandscapeSpot *spot, float takt);
    friend void SpotTaktPlasmaHit(CMatrixEffectLandscapeSpot *spot, float takt);
    friend void SpotTaktMoveTo(CMatrixEffectLandscapeSpot *spot, float takt);
    friend void SpotTaktPointlight(CMatrixEffectLandscapeSpot *spot, float takt);
    friend void SpotTaktVoronka(CMatrixEffectLandscapeSpot *spot, float takt);

    virtual void BeforeDraw(void) override {
        DTRACE();
        m_Texture->Preload();
    };
    virtual void Draw(void) const override {};
    virtual void Takt(float step) override;
    virtual void Release(void) override;

#ifdef _DEBUG
    void BeforeRelease(const char *file, int line) {
        _file = file;
        _line = line;
    };
#endif

    virtual int Priority(void) override;

    static void DrawAll(void);

    void SetColor(DWORD color) { m_Color = color; }
    DWORD GetColor(void) const { return m_Color; }

#ifdef DEAD_CLASS_SPY_ENABLE
    int DCS_UnderSpy(void) const { return sizeof(CMatrixEffectLandscapeSpot); }
#endif
};
