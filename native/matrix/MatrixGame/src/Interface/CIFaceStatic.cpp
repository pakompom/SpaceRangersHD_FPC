// MatrixGame - SR2 Planetary battles engine
// Copyright (C) 2012, Elemental Games, Katauri Interactive, CHK-Games
// Licensed under GPLv2 or any later version
// Refer to the LICENSE file included

#include "CIFaceStatic.h"
#include "CIFaceMenu.h"
#include "CInterface.h"

CIFaceStatic::CIFaceStatic() {
    m_Type = IFACE_STATIC;
    m_xPos = m_yPos = m_zPos = m_xSize = m_ySize = 0;
    m_NextElement = m_PrevElement = NULL;
    m_CurState = IFACE_NORMAL;
}

CIFaceStatic::~CIFaceStatic() {}

bool CIFaceStatic::OnMouseMove(CPoint mouse) {
    if (ElementCatch(mouse)) {
        g_IFaceList->ShowHint(*this);
        if (ElementAlpha(mouse))
            return TRUE;
    }
    else {
        g_IFaceList->HideHint(this);
        return FALSE;
    }
    return false;
}

bool CIFaceStatic::OnMouseLBDown() {
    Action(ON_PRESS);
    return FALSE;
}

void CIFaceStatic::OnMouseLBUp() {
    Action(ON_UN_PRESS);
}

bool CIFaceStatic::OnMouseRBDown() {
    //    CPoint mouse = g_MatrixMap->m_Cursor.GetPos();
    //    if(ElementCatch(mouse) && ElementAlpha(mouse)){
    //        return true;
    //    }else{
    //        return false;
    //    }
    return false;
}
