/* Copyright 2026 lazy-jubei. SPDX-License-Identifier: MIT
 * One thread draws layered windows with UpdateLayeredWindowIndirect, first completely, then only a
 * small part, while the thread that owns them shows and moves them, as WPF popups do.
 * wpf-window-check.swift looks at the pictures. Arguments: SECONDS SEED
 * Build: x86_64-w64-mingw32-clang -O2 layered-window-race.c -o layered-window-race.exe -lgdi32 -luser32 */
#define _WIN32_WINNT 0x0A00
#include <windows.h>
#include <stdio.h>
#include <stdlib.h>
#define N 8
#define W 240
#define H 120
static HWND windows[N];
static volatile LONG ready[N], stop;

static void draw(HWND hwnd, HDC dc, DWORD *bits, BOOL all, int tick)
{
    BLENDFUNCTION blend = {AC_SRC_OVER, 0, 255, AC_SRC_ALPHA};
    UPDATELAYEREDWINDOWINFO info = {sizeof(info)};
    SIZE size = {W, H};
    POINT origin = {0, 0};
    RECT dirty = {60, 45, 130, 75};
    int x, y;

    for (y = 0; y < H; y++) for (x = 0; x < W; x++)
    {
        BOOL corner = (x < 14 || x >= W - 14) && (y < 14 || y >= H - 14);
        BOOL small = x >= dirty.left && x < dirty.right && y >= dirty.top && y < dirty.bottom;
        if (!all && !small) bits[y * W + x] = 0xffff0000;  /* must never be seen */
        else bits[y * W + x] = corner ? 0 : small && (tick & 1) ? 0xff00c000 : 0xff00ff00;
    }
    info.psize = &size; info.hdcSrc = dc; info.pptSrc = &origin; info.pblend = &blend; info.dwFlags = ULW_ALPHA;
    if (!all) info.prcDirty = &dirty;
    UpdateLayeredWindowIndirect(hwnd, &info);
}

static DWORD WINAPI render(void *arg)
{
    BITMAPINFO bmi = {{sizeof(BITMAPINFOHEADER), W, -H, 1, 32}};
    HDC dc = CreateCompatibleDC(0);
    DWORD *bits;
    int i, tick = 0;

    SelectObject(dc, CreateDIBSection(dc, &bmi, DIB_RGB_COLORS, (void **)&bits, 0, 0));
    while (!stop)
    {
        for (i = 0; i < N; i++)
        {
            LONG state = InterlockedCompareExchange(&ready[i], 2, 1);
            if (state) draw(windows[i], dc, bits, state == 1, tick);
        }
        tick++;
        Sleep(tick % 8 ? 0 : 5);
    }
    return 0;
}

static void pump(DWORD ms)
{
    DWORD end = GetTickCount() + ms;
    MSG msg;
    while ((int)(end - GetTickCount()) > 0)
    {
        while (PeekMessageW(&msg, 0, 0, 0, PM_REMOVE)) DispatchMessageW(&msg);
        Sleep(1);
    }
}

int main(int argc, char **argv)
{
    WNDCLASSW wc = {0, DefWindowProcW, 0, 0, GetModuleHandleW(0), 0, 0, 0, 0, L"layered-race"};
    int seconds = atoi(argv[1]), seed = atoi(argv[2]), i, k, rounds = 0;
    DWORD end = GetTickCount() + seconds * 1000;
    WCHAR title[64];
    HANDLE thread;

    SetProcessDPIAware();
    RegisterClassW(&wc);
    srand(seed);
    thread = CreateThread(0, 0, render, 0, 0, 0);
    while ((int)(end - GetTickCount()) > 0)
    {
        for (i = 0; i < N; i++)
        {
            int x = 100 + (i % 4) * 280 + (seed % 5) * 60, y = 200 + (i / 4) * 180 + (seed % 5) * 40;
            swprintf(title, 64, L"stress 6 s%d", seed);
            windows[i] = CreateWindowExW(WS_EX_LAYERED | WS_EX_NOACTIVATE | WS_EX_TOOLWINDOW, L"layered-race",
                    title, WS_POPUP, x, y, W, H, 0, 0, wc.hInstance, 0);
            InterlockedExchange(&ready[i], 1);
            for (k = rand() % 3000; k; k--) YieldProcessor();
            ShowWindow(windows[i], SW_SHOWNA);
            for (k = 0; k < 4; k++)
                SetWindowPos(windows[i], HWND_TOP, x + k, y, 0, 0, SWP_NOSIZE | SWP_NOACTIVATE);
        }
        pump(400);
        swprintf(title, 64, L"stress 6 s%d calm", seed);
        for (i = 0; i < N; i++) SetWindowTextW(windows[i], title);
        pump(3500);
        swprintf(title, 64, L"stress 6 s%d", seed);
        for (i = 0; i < N; i++) { SetWindowTextW(windows[i], title); InterlockedExchange(&ready[i], 0); }
        pump(300);
        for (i = 0; i < N; i++) DestroyWindow(windows[i]);
        rounds++;
    }
    stop = 1;
    WaitForSingleObject(thread, 2000);
    printf("%d rounds\n", rounds);
    return 0;
}
