// MatrixGame - SR2 Planetary battles engine
// Copyright (C) 2012, Elemental Games, Katauri Interactive, CHK-Games
// Licensed under GPLv2 or any later version
// Refer to the LICENSE file included

#pragma once

#include "BaseDef.hpp"
#include <vector>

class CMatrixMapStatic;
class CMatrixGroup;

// The current map owns one live drag. Outlines may outlast the drag briefly,
// but never retain object pointers after the selection has ended.
class CMultiSelection {
    struct Outline {
        Base::CRect rect;
        int age;
    };

    bool active = false;
    Base::CRect bounds{0, 0, 0, 0};
    std::vector<CMatrixMapStatic*> items;
    std::vector<Outline> fading;

public:
    bool Active() const { return active; }
    void Begin(const Base::CPoint &pos);
    void Update(const Base::CPoint &pos);
    void End(CMatrixGroup *destination = nullptr);
    bool Contains(const CMatrixMapStatic *object) const;
    void Remove(const CMatrixMapStatic *object);

    void Tick(int ms);
    bool DrawPass1() const;
    void DrawPass2() const;
    void DrawPassEnd() const;
    void Draw() const;
};
