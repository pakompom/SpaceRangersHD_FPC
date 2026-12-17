// MatrixGame - SR2 Planetary battles engine
// Copyright (C) 2012, Elemental Games, Katauri Interactive, CHK-Games
// Licensed under GPLv2 or any later version
// Refer to the LICENSE file included

#include "Texture.hpp"
#include "3g.hpp"
#include "Helper.hpp"
#include "MatrixSampleStateManager.hpp"

#include "CBlockPar.hpp"
#include "CException.hpp"
#include "CReminder.hpp"

#include <utils.hpp>
#include <fps_counter.hpp>
#include <stupid_logger.hpp>
#include "DiagnosticFile.hpp"

#include <fstream>
#include <bit>
#include <chrono>
#include <thread>

#include <stdio.h>

#ifndef MATRIX_HOSTED
#include "FrameClock.hpp"
#include "KeyState.hpp"
extern int g_ExitState;

#ifdef __GNUC__
    #include "dxerr9.h"
    #define DXGetErrorStringW DXGetErrorString9W
    #define DXGetErrorDescriptionW DXGetErrorDescription9W
#else
    #include "dxerr.h"
#endif // __GNUC__
#endif

HINSTANCE g_HInst = 0;
IDirect3D9 *g_D3D = NULL;
IDirect3DDevice9 *g_D3DD = NULL;
D3DCAPS9 g_D3DDCaps;
HWND g_Wnd = 0;
#ifndef MATRIX_HOSTED
ATOM g_WndA = 0;
bool g_WndExtern = false;
WNDPROC g_WndOldProg = nullptr;
std::wstring g_WndClassName;
#endif
int g_ScreenX = 0, g_ScreenY = 0;
D3DPRESENT_PARAMETERS g_D3Dpp;

#define SMOOTH_COUNT 16

DWORD g_Flags = 0;

int g_MaxFPS;
int g_DrawFPS;

int g_AvailableTexMem;

// Keep the original stages live for callers that subsequently edit one channel.
void SetTextureStages(Matrix::Render::Modulation mode) {
    using namespace Matrix::Render;
    if (mode.rgb == TextureSample || mode.rgb == Factor)
        SetColorOpSelect(0, mode.rgb == TextureSample ? D3DTA_TEXTURE : D3DTA_TFACTOR);
    else
        SetColorOpAnyOrder(0, D3DTOP_MODULATE, D3DTA_TEXTURE, mode.rgb & Diffuse ? D3DTA_DIFFUSE : D3DTA_TFACTOR);

    if (mode.alpha == Diffuse)
        SetAlphaOpDisable(0);
    else if (mode.alpha == TextureSample)
        SetAlphaOpSelect(0, D3DTA_TEXTURE);
    else
        SetAlphaOpAnyOrder(0, D3DTOP_MODULATE, D3DTA_TEXTURE, mode.alpha & Diffuse ? D3DTA_DIFFUSE : D3DTA_TFACTOR);

    if (mode.secondRGB == Factor) {
        SetColorOpAnyOrder(1, D3DTOP_MODULATE, D3DTA_TFACTOR, D3DTA_CURRENT);
        SetAlphaOpSelect(1, D3DTA_CURRENT);
    } else if (mode.secondRGB == Diffuse) {
        SetColorOpAnyOrder(1, D3DTOP_MODULATE, D3DTA_DIFFUSE, D3DTA_CURRENT);
        SetAlphaOpDisable(1);
    }
    SetColorOpDisable(mode.secondRGB ? 2 : 1);
#ifdef MATRIX_HOSTED
    g_D3DD->SetModulation(mode);
#endif
}

#ifdef DO_SMART_COLOROPS

STextureStageOp g_ColorOp[8] = {
        {D3DTOP_DISABLE, D3DTA_CURRENT, D3DTA_CURRENT}, {D3DTOP_DISABLE, D3DTA_CURRENT, D3DTA_CURRENT},
        {D3DTOP_DISABLE, D3DTA_CURRENT, D3DTA_CURRENT}, {D3DTOP_DISABLE, D3DTA_CURRENT, D3DTA_CURRENT},
        {D3DTOP_DISABLE, D3DTA_CURRENT, D3DTA_CURRENT}, {D3DTOP_DISABLE, D3DTA_CURRENT, D3DTA_CURRENT},
        {D3DTOP_DISABLE, D3DTA_CURRENT, D3DTA_CURRENT}, {D3DTOP_DISABLE, D3DTA_CURRENT, D3DTA_CURRENT}};
STextureStageOp g_AlphaOp[8] = {
        {D3DTOP_DISABLE, D3DTA_CURRENT, D3DTA_CURRENT}, {D3DTOP_DISABLE, D3DTA_CURRENT, D3DTA_CURRENT},
        {D3DTOP_DISABLE, D3DTA_CURRENT, D3DTA_CURRENT}, {D3DTOP_DISABLE, D3DTA_CURRENT, D3DTA_CURRENT},
        {D3DTOP_DISABLE, D3DTA_CURRENT, D3DTA_CURRENT}, {D3DTOP_DISABLE, D3DTA_CURRENT, D3DTA_CURRENT},
        {D3DTOP_DISABLE, D3DTA_CURRENT, D3DTA_CURRENT}, {D3DTOP_DISABLE, D3DTA_CURRENT, D3DTA_CURRENT}};
#endif

#ifdef MATRIX_HOSTED
std::wstring CExceptionD3D::Info() const {
    return L"Matrix rendering operation failed (" + std::to_wstring(m_Error) + L")";
}
#else
static D3DGAMMARAMP g_StoreRamp0;
static D3DGAMMARAMP g_StoreRamp1;

LRESULT CALLBACK L3G_WndProc(HWND, UINT, WPARAM, LPARAM) noexcept;

#ifdef _DEBUG
#include "D3DControl.hpp"

int D3DResource::m_IB_cnt;
int D3DResource::m_VB_cnt;
int D3DResource::m_TEX_cnt;
DWORD D3DResource::m_UID_current;
D3DResource *D3DResource::m_First;
D3DResource *D3DResource::m_Last;

void D3DResource::StaticInit(void) {
    m_IB_cnt = 0;
    m_VB_cnt = 0;
    m_TEX_cnt = 0;
    m_UID_current = 0;
    m_First = NULL;
    m_Last = NULL;
}
void D3DResource::Dump(D3DResType t) {
    std::string buf{"D3D Dump\n"};
    D3DResource *el = m_First;
    while (el)
    {
        if (t == el->m_Type)
        {
            if (buf.length() < 65000)
            {
                buf += utils::format("%u : %s - %i\n", el->m_UID, el->m_File, el->m_Line);
            }
        }
        el = el->m_Next;
    }

    // MessageBox(g_Wnd, buf.c_str(), "D3D Dump", MB_ICONINFORMATION);

    Base::WriteDiagnosticFile("debug_dump.txt", buf);
}
#endif

std::wstring CExceptionD3D::Info() const
{
    return CException::Info() +
           utils::format(
               L"Text: {%ls} %s",
               DXGetErrorStringW(m_Error),
               DXGetErrorDescriptionW(m_Error)).c_str();
}

void L3GInitAsEXE(HINSTANCE hinst, CBlockPar& bpcfg, const wchar* sysname, const wchar* captionname) {
    RECT tr;

    L3GDeinit();

    g_HInst = hinst;
    g_Wnd = NULL;
    g_WndExtern = false;

    int cntpar = bpcfg.ParGet(L"FullScreen").GetCountPar(L",");

    ParamParser str(bpcfg.ParGet(L"Resolution"));
    if (str.GetCountPar(L",") < 2)
        ERROR_E;
    g_ScreenX = str.GetStrPar(0, L",").GetInt();
    if (g_ScreenX <= 0)
        g_ScreenX = 1;
    g_ScreenY = str.GetStrPar(1, L",").GetInt();
    if (g_ScreenY <= 0)
        g_ScreenY = 1;

    if (cntpar < 1)
        SETFLAG(g_Flags, GFLAG_FULLSCREEN);
    else
        INITFLAG(g_Flags, GFLAG_FULLSCREEN, bpcfg.ParGet(L"FullScreen").GetStrPar(0, L",").GetInt() == 1);

    int bpp;
    if (cntpar < 2)
        bpp = 32;
    else {
        bpp = bpcfg.ParGet(L"FullScreen").GetStrPar(1, L",").GetInt();
        if (bpp != 16 && bpp != 32)
            bpp = 32;
    }

    int refresh;

    if (cntpar < 3)
        refresh = 0;
    else
        refresh = bpcfg.ParGet(L"FullScreen").GetStrPar(2, L",").GetInt();

    g_WndClassName = sysname;
    g_WndClassName += L"_wc";
    std::string classname{utils::from_wstring(g_WndClassName)};

    WNDCLASSEX wcex;
    wcex.cbSize = sizeof(WNDCLASSEX);
    wcex.style = CS_HREDRAW | CS_VREDRAW | CS_DBLCLKS;
    wcex.lpfnWndProc = (WNDPROC)L3G_WndProc;
    wcex.cbClsExtra = 0;
    wcex.cbWndExtra = 0;
    wcex.hInstance = g_HInst;
    wcex.hIcon = NULL;
    wcex.hCursor = LoadCursor(NULL, IDC_ARROW);
    wcex.hbrBackground = 0;  //(HBRUSH)(COLOR_WINDOW+1);
    wcex.lpszMenuName = NULL;
    wcex.lpszClassName = classname.c_str();
    wcex.hIconSm = NULL;
    if (!(g_WndA = RegisterClassEx(&wcex)))
        ERROR_E;

    tr.left = 0;
    tr.top = 0;
    tr.right = g_ScreenX;
    tr.bottom = g_ScreenY;
    lgr.debug("Requested resolution: {}x{}")(g_ScreenX, g_ScreenY);
    if (!FLAG(g_Flags, GFLAG_FULLSCREEN))
    {
        lgr.debug("CreateWindow() in windowed mode");

        AdjustWindowRectEx(&tr, WS_OVERLAPPED | WS_BORDER | WS_CAPTION | WS_SYSMENU, false, 0);

        lgr.debug("Adjusted window: pos {}x{}, size {}x{}")(tr.left, tr.top, tr.right - tr.left, tr.bottom - tr.top);
        g_Wnd =
            CreateWindow(
                classname.c_str(), utils::from_wstring(captionname).c_str(),
                WS_OVERLAPPED | WS_BORDER | WS_CAPTION | WS_SYSMENU,
                0, 0, tr.right - tr.left, tr.bottom - tr.top, NULL, NULL, g_HInst, NULL);
    }
    else
    {
        lgr.debug("CreateWindow() in fullscreen mode");
        g_Wnd =
            CreateWindow(
                classname.c_str(), utils::from_wstring(captionname).c_str(),
                WS_POPUP,
                0, 0, tr.right - tr.left, tr.bottom - tr.top, NULL, NULL, g_HInst, NULL);
    }
    if (!g_Wnd)
    {
        lgr.error("CreateWindow() failed");
        ERROR_E;
    }

    GetClientRect(g_Wnd, &tr);
    if ((g_ScreenX != (tr.right - tr.left)) || (g_ScreenY != (tr.bottom - tr.top)))
    {
        auto str =
            utils::format(
                "Resolution error: expected %dx%d, actual %dx%d",
                g_ScreenX,
                g_ScreenY,
                (int)(tr.right - tr.left),
                (int)(tr.bottom - tr.top));

        lgr.error(str);
        ERROR_S(utils::to_wstring(str));
    }

    g_D3D = Direct3DCreate9(D3D_SDK_VERSION);
    if (!g_D3D)
    {
        ERROR_S(L"Direct3DCreate9 failed");
    }

    D3DDISPLAYMODE mode;
    ASSERT_DX(g_D3D->GetAdapterDisplayMode(D3DADAPTER_DEFAULT, &mode));

    D3DPRESENT_PARAMETERS d3dpp;
    memset(&d3dpp, 0, sizeof(d3dpp));
    d3dpp.BackBufferWidth = g_ScreenX;
    d3dpp.BackBufferHeight = g_ScreenY;
    d3dpp.BackBufferFormat = mode.Format;
    d3dpp.BackBufferCount = 2;
    d3dpp.SwapEffect = D3DSWAPEFFECT_FLIP;
    d3dpp.Windowed = !FLAG(g_Flags, GFLAG_FULLSCREEN);
    d3dpp.EnableAutoDepthStencil = 0;
    d3dpp.PresentationInterval = D3DPRESENT_INTERVAL_ONE;

    auto cd_res =
        g_D3D->CreateDevice(
            D3DADAPTER_DEFAULT,
            D3DDEVTYPE_HAL,
            g_Wnd,
            D3DCREATE_HARDWARE_VERTEXPROCESSING | D3DCREATE_MULTITHREADED,
            &d3dpp,
            &g_D3DD
        );

    switch(cd_res)
    {
        case D3D_OK: break;
        case D3DERR_DEVICELOST:
            ERROR_S(L"CreateDevice failed: D3DERR_DEVICELOST");
        case D3DERR_INVALIDCALL:
            ERROR_S(L"CreateDevice failed: D3DERR_INVALIDCALL");
        case D3DERR_NOTAVAILABLE:
            ERROR_S(L"CreateDevice failed: D3DERR_NOTAVAILABLE");
        case D3DERR_OUTOFVIDEOMEMORY:
            ERROR_S(L"CreateDevice failed: D3DERR_OUTOFVIDEOMEMORY");
    }

    SetWindowLongPtr(g_Wnd, GWLP_WNDPROC, reinterpret_cast<LONG_PTR>(L3G_WndProc));

    IDirect3DSurface9 *surf;
    g_D3DD->GetRenderTarget(0, &surf);
    if (!(surf == NULL))
        g_D3DD->ColorFill(surf, NULL, 0);
    surf->Release();

    DWORD interval = D3DPRESENT_INTERVAL_IMMEDIATE;

    ZeroMemory(&g_D3Dpp, sizeof(g_D3Dpp));
    D3DDISPLAYMODE d3ddm;

    if (!FLAG(g_Flags, GFLAG_FULLSCREEN)) {
        ASSERT_DX(g_D3D->GetAdapterDisplayMode(D3DADAPTER_DEFAULT, &d3ddm));
        if (d3ddm.Format == D3DFMT_X8R8G8B8) {
            d3ddm.Format = D3DFMT_A8R8G8B8;
            bpp = 32;
        }
        else {
            bpp = 16;
        }

        g_D3Dpp.Windowed = TRUE;
        g_D3Dpp.BackBufferFormat = d3ddm.Format;
        // d3dpp.AutoDepthStencilFormat = D3DFMT_D16;
        g_D3Dpp.BackBufferCount = 2;              // triple buffer
    }
    else {
        g_D3Dpp.Windowed = FALSE;
        g_D3Dpp.BackBufferFormat = (bpp == 16) ? D3DFMT_R5G6B5 : D3DFMT_A8R8G8B8;
        g_D3Dpp.FullScreen_RefreshRateInHz = refresh;
    }

    g_D3Dpp.SwapEffect = D3DSWAPEFFECT_FLIP;
    g_D3Dpp.EnableAutoDepthStencil = TRUE;
    g_D3Dpp.AutoDepthStencilFormat = D3DFMT_D24S8;
    g_D3Dpp.PresentationInterval = interval;  // vsync off
    g_D3Dpp.BackBufferWidth = g_ScreenX;
    g_D3Dpp.BackBufferHeight = g_ScreenY;
    g_D3Dpp.EnableAutoDepthStencil = TRUE;
    g_D3Dpp.Flags = D3DPRESENTFLAG_DISCARD_DEPTHSTENCIL;
    g_D3Dpp.hDeviceWindow = g_Wnd;

    // Set default settings
    UINT AdapterToUse = D3DADAPTER_DEFAULT;
    D3DDEVTYPE DeviceType = D3DDEVTYPE_HAL;

    SETFLAG(g_Flags, GFLAG_STENCILAVAILABLE);

    ASSERT_DX(g_D3DD->GetDeviceCaps(&g_D3DDCaps));

    INITFLAG(g_Flags, GFLAG_GAMMA, g_D3DDCaps.Caps2 & D3DCAPS2_CANCALIBRATEGAMMA);

    if (FLAG(g_Flags, GFLAG_GAMMA))
        g_D3DD->GetGammaRamp(0, &g_StoreRamp0);

    g_AvailableTexMem = g_D3DD->GetAvailableTextureMem() / (1024 * 1024);

#ifdef DO_SMART_COLOROPS
    for (int i = 0; i < 8; i++) {
        ASSERT_DX(g_D3DD->SetTextureStageState(i, D3DTSS_COLOROP, D3DTOP_DISABLE));
        ASSERT_DX(g_D3DD->SetTextureStageState(i, D3DTSS_COLORARG1, D3DTA_CURRENT));
        ASSERT_DX(g_D3DD->SetTextureStageState(i, D3DTSS_COLORARG2, D3DTA_CURRENT));
        ASSERT_DX(g_D3DD->SetTextureStageState(i, D3DTSS_ALPHAOP, D3DTOP_DISABLE));
        ASSERT_DX(g_D3DD->SetTextureStageState(i, D3DTSS_ALPHAARG1, D3DTA_CURRENT));
        ASSERT_DX(g_D3DD->SetTextureStageState(i, D3DTSS_ALPHAARG2, D3DTA_CURRENT));
    }
#endif
}

void L3GInitAsDLL(
    HINSTANCE hinst,
    [[maybe_unused]] CBlockPar& bpcfg,
    [[maybe_unused]] const wchar* sysname,
    [[maybe_unused]] const wchar* captionname,
    HWND hwnd,
    uintptr_t FDirect3D,
    uintptr_t FD3DDevice)
{
    // RECT tr;

    L3GDeinit();

    g_HInst = hinst;
    g_Wnd = hwnd;
    g_WndExtern = true;

    g_D3D = (IDirect3D9 *)FDirect3D;
    g_D3DD = (IDirect3DDevice9 *)FD3DDevice;

    g_WndOldProg = reinterpret_cast<WNDPROC>(SetWindowLongPtr(
        g_Wnd, GWLP_WNDPROC, reinterpret_cast<LONG_PTR>(L3G_WndProc)));
    if (!g_WndOldProg) ERROR_E;

    /*IDirect3DSurface9 * surf;
    g_D3DD->GetRenderTarget(0,&surf);
    if (!(surf==NULL)) g_D3DD->ColorFill(surf, NULL, 0);
    surf->Release();*/

    ASSERT_DX(g_D3DD->GetDeviceCaps(&g_D3DDCaps));

    INITFLAG(g_Flags, GFLAG_GAMMA, g_D3DDCaps.Caps2 & D3DCAPS2_CANCALIBRATEGAMMA);

    if (FLAG(g_Flags, GFLAG_GAMMA))
        g_D3DD->GetGammaRamp(0, &g_StoreRamp0);

    g_AvailableTexMem = g_D3DD->GetAvailableTextureMem() / (1024 * 1024);

#ifdef DO_SMART_COLOROPS
    for (int i = 0; i < 8; i++) {
        ASSERT_DX(g_D3DD->SetTextureStageState(i, D3DTSS_COLOROP, D3DTOP_DISABLE));
        ASSERT_DX(g_D3DD->SetTextureStageState(i, D3DTSS_COLORARG1, D3DTA_CURRENT));
        ASSERT_DX(g_D3DD->SetTextureStageState(i, D3DTSS_COLORARG2, D3DTA_CURRENT));
        ASSERT_DX(g_D3DD->SetTextureStageState(i, D3DTSS_ALPHAOP, D3DTOP_DISABLE));
        ASSERT_DX(g_D3DD->SetTextureStageState(i, D3DTSS_ALPHAARG1, D3DTA_CURRENT));
        ASSERT_DX(g_D3DD->SetTextureStageState(i, D3DTSS_ALPHAARG2, D3DTA_CURRENT));
    }
#endif
}

void L3GDeinit() {
    if (FLAG(g_Flags, GFLAG_GAMMA)) {
        g_D3DD->SetGammaRamp(0, D3DSGR_NO_CALIBRATION, &g_StoreRamp0);
        g_D3DD->SetGammaRamp(1, D3DSGR_NO_CALIBRATION, &g_StoreRamp1);
    }

#if (defined _DEBUG) && !(defined _RELDEBUG)
    CHelper::ClearAll();
#endif

    /*
        if(g_D3DD)
        {
            int ref = g_D3DD->Release();
            g_D3DD=NULL;
        }
        if(g_D3D)
        {
            int ref = g_D3D->Release();
            g_D3D=NULL;
        }*/
    ZeroMemory(&g_D3DDCaps, sizeof(D3DCAPS9));

    if (g_WndA)
    {
        if (g_Wnd)
        {
            DestroyWindow(g_Wnd);
            g_Wnd = 0;
        }
        UnregisterClass(utils::from_wstring(g_WndClassName).c_str(), g_HInst);
        g_WndA = 0;
    }
    if (g_WndExtern && g_Wnd && g_WndOldProg)
        SetWindowLongPtr(g_Wnd, GWLP_WNDPROC, reinterpret_cast<LONG_PTR>(g_WndOldProg));
    g_WndOldProg = nullptr;
    g_WndExtern = false;
    g_Wnd = nullptr;
    Input::clear();
}

bool processInput(UINT message, WPARAM wParam, LPARAM lParam);

int L3GRun()
{
    Matrix::Runtime::FrameClock frameClock;

    // int smooth[SMOOTH_COUNT];
    // int smooths = SMOOTH_COUNT * 10;
    // int smp = 0;
    // for (int i = 0; i < SMOOTH_COUNT; ++i)
    //     smooth[i] = 10;

    fps_counter<100> fps;
    MSG msg;


    while (true)
    {
        while (PeekMessage(&msg, NULL, 0, 0, PM_REMOVE))
        {
            DispatchMessage(&msg); // Effectively calls L3GWndProc() handler
        }
        if (FLAG(g_Flags, GFLAG_APPCLOSE) || FLAG(g_Flags, GFLAG_EXITLOOP))
        {
            break;
        }

        const bool active = FLAG(g_Flags, GFLAG_APPACTIVE) && g_FormCur;
        const int delta = frameClock.step(Matrix::Runtime::FrameClock::Clock::now(), active,
                                           FLAG(g_Flags, GFLAG_4SPEED));
        if (!active) {
            // Wake when the next host/window message arrives instead of spinning.
            MsgWaitForMultipleObjectsEx(0, nullptr, 16, QS_ALLINPUT, MWMO_INPUTAVAILABLE);
            continue;
        }

        // TODO: bring smoothness back?
        // smooths -= smooth[smp];
        // smooths += delta;
        // smooth[smp] = delta;
        // smp = (smp + 1) & (SMOOTH_COUNT - 1);

        // delta = smooths / SMOOTH_COUNT;

#ifdef _DEBUG
        SETFLAG(g_Flags, GFLAG_TAKTINPROGRESS);
#endif

        lgr.add_ticks(delta);
        SRemindCore::Takt(delta);
        g_FormCur->Takt(delta);
#ifdef _DEBUG
        RESETFLAG(g_Flags, GFLAG_TAKTINPROGRESS);
#endif

        // TODO: maybe add back FPS limit?
        g_FormCur->Draw();
#if (defined _DEBUG) && !(defined _RELDEBUG)
        CHelper::AfterDraw();
#endif
        fps++;

        g_DrawFPS = fps.count();

        g_AvailableTexMem = g_D3DD->GetAvailableTextureMem() / (1024 * 1024);
    }

    return 1;
}

/**
 * @brief Calls corresponding input handlers on the game's form.
 *
 * @return true if input should be propagated to the OS for additional handling
 *          (for example if we don't handle such messages), false otherwise
 */
bool processInput(UINT message, WPARAM wParam, LPARAM lParam)
{
    int16_t mouse_y = HIWORD(lParam);
    int16_t mouse_x = LOWORD(lParam);
    int16_t hi_wparam = HIWORD(wParam);

    bool propagate = false;
    auto key = static_cast<std::uint8_t>(wParam);
    if (message == WM_KEYDOWN || message == WM_KEYUP || message == WM_SYSKEYDOWN || message == WM_SYSKEYUP) {
        if (key == Input::Key::Shift)
            key = static_cast<std::uint8_t>(MapVirtualKeyW((lParam >> 16) & 0xff, MAPVK_VSC_TO_VK_EX));
        else if (key == Input::Key::Control)
            key = (lParam & (1 << 24)) ? Input::Key::RightControl : Input::Key::LeftControl;
        else if (key == Input::Key::Alt)
            key = (lParam & (1 << 24)) ? Input::Key::RightAlt : Input::Key::LeftAlt;
    }

    switch (message)
    {
        case WM_MOUSEWHEEL:
            g_FormCur->MouseKey(B_WHEEL, hi_wparam / 120, mouse_x, mouse_y);
            break;
        case WM_MOUSEMOVE:
            g_FormCur->MouseMove(mouse_x, mouse_y);
            break;
        case WM_LBUTTONDOWN:
            g_FormCur->MouseKey(B_DOWN, Matrix::Input::Key::MouseLeft, mouse_x, mouse_y);
            break;
        case WM_LBUTTONDBLCLK:
            g_FormCur->MouseKey(B_DOUBLE, Matrix::Input::Key::MouseLeft, mouse_x, mouse_y);
            break;
        case WM_RBUTTONDOWN:
            g_FormCur->MouseKey(B_DOWN, Matrix::Input::Key::MouseRight, mouse_x, mouse_y);
            break;
        case WM_RBUTTONDBLCLK:
            g_FormCur->MouseKey(B_DOUBLE, Matrix::Input::Key::MouseRight, mouse_x, mouse_y);
            break;
        case WM_MBUTTONDOWN:
            g_FormCur->MouseKey(B_DOWN, Matrix::Input::Key::MouseMiddle, mouse_x, mouse_y);
            break;
        case WM_LBUTTONUP:
            g_FormCur->MouseKey(B_UP, Matrix::Input::Key::MouseLeft, mouse_x, mouse_y);
            break;
        case WM_RBUTTONUP:
            g_FormCur->MouseKey(B_UP, Matrix::Input::Key::MouseRight, mouse_x, mouse_y);
            break;
        case WM_MBUTTONUP:
            g_FormCur->MouseKey(B_UP, Matrix::Input::Key::MouseMiddle, mouse_x, mouse_y);
            break;
        case WM_KEYDOWN:
        case WM_SYSKEYDOWN:
            g_FormCur->Keyboard(true, key);
            propagate = true;
            break;
        case WM_KEYUP:
        case WM_SYSKEYUP:
            g_FormCur->Keyboard(false, key);
            propagate = true;
            break;
        default:
            propagate = true;
            break;
    }

    return propagate;
}

/**
 * @brief Window message callback handler.
 *
 * Called either by DispatchMessage() or by other means.
 */
static LRESULT processWindowMessage(HWND hWnd, UINT message, WPARAM wParam, LPARAM lParam)
{
    switch (message)
    {
        case WM_PAINT:
            break;
        // case WM_ACTIVATE:
        case WM_ACTIVATEAPP:
        {
            if (!wParam) Input::clear();
            if (FLAG(g_Flags, GFLAG_KEEPALIVE))
            {
                // don't minimize or pause the game when keepalive flag is set
                break;
            }
            if (wParam != 0)
            {
                SETFLAG(g_Flags, GFLAG_APPACTIVE);
                if (FLAG(g_Flags, GFLAG_FULLSCREEN))
                {
                    ShowWindow(g_Wnd, SW_MAXIMIZE);
                }
                else
                {
                    ShowWindow(g_Wnd, SW_RESTORE);
                }
                // if (g_D3DD->TestCooperativeLevel() == D3DERR_DEVICENOTRESET) {g_D3DD->Reset(&g_D3Dpp);}
                if (g_FormCur)
                {
                    g_FormCur->SystemEvent(SYSEV_ACTIVATED);
                }
            }
            else
            {
                RESETFLAG(g_Flags, GFLAG_APPACTIVE);
                if (g_FormCur)
                {
                    g_FormCur->SystemEvent(SYSEV_DEACTIVATING);
                }

                ShowWindow(g_Wnd, SW_MINIMIZE);
                ClipCursor(NULL);
            }
            break;
        }
        case WM_SETCURSOR:
            return true;  // prevent Windows from setting cursor to window class cursor
        case WM_DESTROY:
        case WM_CLOSE:
        case WM_QUIT:
            SETFLAG(g_Flags, GFLAG_APPCLOSE);
            //          PostQuitMessage(0);
            return 0;
    }

    if (g_FormCur && FLAG(g_Flags, GFLAG_APPACTIVE))
    {
        bool propagate = processInput(message, wParam, lParam);
        if (!propagate)
        {
            return 0;
        }
    }

    if (g_WndExtern && g_WndOldProg)
        return CallWindowProc(g_WndOldProg, hWnd, message, wParam, lParam);
    return DefWindowProc(hWnd, message, wParam, lParam);
}

LRESULT CALLBACK L3G_WndProc(HWND hWnd, UINT message, WPARAM wParam, LPARAM lParam) noexcept {
    try { return processWindowMessage(hWnd, message, wParam, lParam); }
    catch (...) {
        // The OS callback is an ABI boundary too. End this battle through its
        // normal loop/cleanup path rather than unwinding through user32.
        Input::clear();
        SETFLAG(g_Flags, GFLAG_EXITLOOP);
        g_ExitState = 100;
        return 0;
    }
}

////////////////////////////////////////////////////////////////////////////////
////////////////////////////////////////////////////////////////////////////////
////////////////////////////////////////////////////////////////////////////////
#endif

void S3D_Default() {
    D3DXMATRIX mWorld;
    D3DXMatrixIdentity(&mWorld);
    ASSERT_DX(g_D3DD->SetTransform(D3DTS_WORLD, &mWorld));

    float fBias = -1.0f;

    for (int i = 0; i < 8; i++) {
        ASSERT_DX(g_Sampler.SetState(i, D3DSAMP_MAGFILTER, D3DTEXF_LINEAR));
        ASSERT_DX(g_Sampler.SetState(i, D3DSAMP_MINFILTER, D3DTEXF_LINEAR));

        ASSERT_DX(g_D3DD->SetSamplerState(i, D3DSAMP_ADDRESSU, D3DTADDRESS_WRAP));
        ASSERT_DX(g_D3DD->SetSamplerState(i, D3DSAMP_ADDRESSV, D3DTADDRESS_WRAP));

        ASSERT_DX(g_Sampler.SetState(i, D3DSAMP_MIPFILTER, D3DTEXF_LINEAR));
        ASSERT_DX(g_D3DD->SetSamplerState(i, D3DSAMP_MIPMAPLODBIAS, std::bit_cast<DWORD>(fBias)));

        ASSERT_DX(g_D3DD->SetTexture(i, NULL));
        ASSERT_DX(g_D3DD->SetTextureStageState(i, D3DTSS_TEXCOORDINDEX, 0));
    }

    ASSERT_DX(g_D3DD->SetRenderState(D3DRS_SHADEMODE, D3DSHADE_GOURAUD));

    // ASSERT_DX(g_D3DD->SetRenderState(D3DRS_TEXTUREFACTOR,		0xffffffff ));

    ASSERT_DX(g_D3DD->SetRenderState(D3DRS_ALPHABLENDENABLE, FALSE));
    ASSERT_DX(g_D3DD->SetRenderState(D3DRS_SRCBLEND, D3DBLEND_SRCALPHA));
    ASSERT_DX(g_D3DD->SetRenderState(D3DRS_DESTBLEND, D3DBLEND_INVSRCALPHA));
    ASSERT_DX(g_D3DD->SetRenderState(D3DRS_ALPHATESTENABLE, FALSE));
    ASSERT_DX(g_D3DD->SetRenderState(D3DRS_ALPHAREF, 0x08));
    ASSERT_DX(g_D3DD->SetRenderState(D3DRS_ALPHAFUNC, D3DCMP_GREATEREQUAL));

    ASSERT_DX(g_D3DD->SetRenderState(D3DRS_CULLMODE, D3DCULL_CCW));

    ASSERT_DX(g_D3DD->SetRenderState(D3DRS_LIGHTING, FALSE));

    ASSERT_DX(g_D3DD->SetRenderState(D3DRS_ZENABLE, D3DZB_TRUE));
    ASSERT_DX(g_D3DD->SetRenderState(D3DRS_ZWRITEENABLE, TRUE));
    ASSERT_DX(g_D3DD->SetRenderState(D3DRS_ZFUNC, D3DCMP_LESSEQUAL));
    // ASSERT_DX(g_D3DD->SetRenderState(D3DRS_ZFUNC,				D3DCMP_LESS));
}
