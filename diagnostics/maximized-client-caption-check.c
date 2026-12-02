#define _WIN32_WINNT 0x0a00
#define NTDDI_VERSION 0x0a000002

#include <stdio.h>
#include <windows.h>

static LRESULT CALLBACK client_caption_proc(HWND window, UINT message, WPARAM wparam, LPARAM lparam)
{
    if (message == WM_NCCALCSIZE)
    {
        RECT *client = wparam ? ((NCCALCSIZE_PARAMS *)lparam)->rgrc : (RECT *)lparam;

        if (IsZoomed(window))
            InflateRect(client, -5, -5);
        return 0;
    }
    return DefWindowProcW(window, message, wparam, lparam);
}

static BOOL check_caption(HWND window, const char *name, BOOL maximized, BOOL custom)
{
    RECT frame, client, clip;
    HDC dc;
    HRGN visible_region;
    HWND control;
    int clip_type;
    POINT point;
    BOOL hit, control_visible, geometry_ok, border_clipped = TRUE;
    RECT control_rect;

    GetWindowRect(window, &frame);
    GetClientRect(window, &client);
    control = CreateWindowExW(0, L"EDIT", L"Search", WS_CHILD | WS_VISIBLE,
                              client.right - 180, 0, 150, 24, window, NULL, NULL, NULL);
    if (!control)
        return FALSE;

    point.x = 75;
    point.y = 12;
    ClientToScreen(control, &point);
    GetWindowRect(control, &control_rect);
    hit = WindowFromPoint(point) == control;
    dc = GetDC(control);
    clip_type = dc ? GetClipBox(dc, &clip) : ERROR;
    visible_region = CreateRectRgn(0, 0, 0, 0);
    control_visible = dc && visible_region && GetRandomRgn(dc, visible_region, SYSRGN) == 1 &&
                      RectInRegion(visible_region, &control_rect) &&
                      PtInRegion(visible_region, control_rect.left, control_rect.top) &&
                      PtInRegion(visible_region, control_rect.right - 1, control_rect.bottom - 1);
    if (visible_region)
        DeleteObject(visible_region);
    if (dc)
        ReleaseDC(control, dc);
    DestroyWindow(control);

    MapWindowPoints(window, NULL, (POINT *)&client, 2);
    if (custom && maximized)
    {
        dc = GetWindowDC(window);
        visible_region = CreateRectRgn(0, 0, 0, 0);
        border_clipped = dc && visible_region && GetRandomRgn(dc, visible_region, SYSRGN) == 1 &&
                         GetRgnBox(visible_region, &clip) >= SIMPLEREGION && EqualRect(&clip, &client);
        if (visible_region)
            DeleteObject(visible_region);
        if (dc)
            ReleaseDC(window, dc);
    }
    geometry_ok = (!!IsZoomed(window) == !!maximized) &&
                  (custom ? client.top - frame.top == (maximized ? 5 : 0)
                          : client.top - frame.top > client.left - frame.left);
    printf("%s: top inset %ld, side inset %ld, clip %d, control visible %d, hit %d, border clipped %d\n",
           name, client.top - frame.top, client.left - frame.left, clip_type, control_visible, hit, border_clipped);
    return geometry_ok && clip_type >= SIMPLEREGION && control_visible && hit && border_clipped;
}

static BOOL check_window(const WCHAR *class_name, BOOL custom)
{
    WNDCLASSW class = {0};
    HWND window;
    BOOL passed;

    class.hInstance = GetModuleHandleW(NULL);
    class.lpfnWndProc = custom ? client_caption_proc : DefWindowProcW;
    class.lpszClassName = class_name;
    if (!RegisterClassW(&class))
        return FALSE;

    window = CreateWindowExW(WS_EX_NOACTIVATE, class_name, L"Caption geometry test",
                             WS_OVERLAPPEDWINDOW, 160, 180, 500, 300,
                             NULL, NULL, class.hInstance, NULL);
    if (!window)
        return FALSE;

    ShowWindow(window, SW_SHOWNOACTIVATE);
    passed = check_caption(window, custom ? "client caption, restored" : "system caption, restored", FALSE, custom);
    ShowWindow(window, SW_SHOWMAXIMIZED);
    if (!check_caption(window, custom ? "client caption, maximized" : "system caption, maximized", TRUE, custom))
        passed = FALSE;
    ShowWindow(window, SW_SHOWNOACTIVATE);
    if (!check_caption(window, custom ? "client caption, restored again" : "system caption, restored again", FALSE, custom))
        passed = FALSE;
    DestroyWindow(window);
    return passed;
}

int main(void)
{
    BOOL custom, standard;

    SetProcessDpiAwarenessContext(DPI_AWARENESS_CONTEXT_PER_MONITOR_AWARE_V2);
    custom = check_window(L"ClientCaptionTest", TRUE);
    standard = check_window(L"SystemCaptionTest", FALSE);
    return custom && standard ? 0 : 1;
}
