// MatrixGame - SR2 Planetary battles engine
// Copyright (C) 2012, Elemental Games, Katauri Interactive, CHK-Games
// Licensed under GPLv2 or any later version
// Refer to the LICENSE file included

#include "Form.hpp"
#include "CException.hpp"
#include "BaseDef.hpp"
#include "Tracer.hpp"

CForm *g_FormFirst;
CForm *g_FormLast;
CForm *g_FormCur;

////////////////////////////////////////////////////////////////////////////////
////////////////////////////////////////////////////////////////////////////////
////////////////////////////////////////////////////////////////////////////////
CForm::CForm() : Base::CMain(), m_Name() {
    DTRACE();

    m_FormPrev = NULL;
    m_FormNext = NULL;

    LIST_ADD(this, g_FormFirst, g_FormLast, m_FormPrev, m_FormNext);
}

CForm::~CForm() {
    DTRACE();

    if (g_FormCur == this) g_FormCur = nullptr;
    LIST_DEL(this, g_FormFirst, g_FormLast, m_FormPrev, m_FormNext);
}

void CForm::StaticInit(void) {
    if (g_FormFirst || g_FormCur) ERROR_S(L"Cannot reset the form registry while forms are alive");
    g_FormFirst = NULL;
    g_FormLast = NULL;
    g_FormCur = NULL;
}

////////////////////////////////////////////////////////////////////////////////
////////////////////////////////////////////////////////////////////////////////
////////////////////////////////////////////////////////////////////////////////

void FormChange(CForm *form) {
    DTRACE();
    static bool changing = false;
    if (changing) ERROR_S(L"Reentrant form transition");
    if (g_FormCur == form) return;
    changing = true;
    struct Reset { bool& flag; ~Reset() { flag = false; } } reset{changing};
    auto* previous = g_FormCur;
    g_FormCur = nullptr;
    if (previous) previous->Leave();
    if (!form) return;
    g_FormCur = form;
    try { form->Enter(); }
    catch (...) {
        g_FormCur = nullptr;
        try { form->Leave(); } catch (...) {}
        throw;
    }
}
