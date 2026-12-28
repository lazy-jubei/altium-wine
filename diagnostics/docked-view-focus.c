/* Build as X2.EXE. Run under Wine in an isolated prefix, with --before or --after. */
#include <windows.h>
#include <stdio.h>
#include <string.h>

int main(int argc, char **argv)
{
    WNDCLASSW cls = {0};
    const WCHAR *classes[] = {L"TDocumentForm", L"TClientBarControl", L"TViewComponent"};
    int after = argc == 2 && !strcmp(argv[1], "--after"), failures = 0;
    if (argc != 2 || (!after && strcmp(argv[1], "--before"))) return 64;
    cls.lpfnWndProc = DefWindowProcW;
    cls.hInstance = GetModuleHandleW(NULL);
    for (unsigned i = 0; i < 3; ++i)
    {
        cls.lpszClassName = classes[i];
        if (!RegisterClassW(&cls)) return 2;
    }
    HWND frame = CreateWindowW(classes[0], L"Docked view test", WS_POPUP | WS_VISIBLE,
                               -9000, -9000, 64, 64, NULL, NULL, cls.hInstance, NULL);
    SetActiveWindow(frame);
    for (int i = 0; i < 3; ++i)
    {
        DWORD style = WS_CHILD | WS_VISIBLE;
        HWND panel = CreateWindowW(i == 1 ? L"STATIC" : classes[1], L"", style,
                                   0, 0, 60, 60, frame, NULL, cls.hInstance, NULL);
        HWND view = CreateWindowW(classes[2], L"", style, 0, 0, 50, 50, panel, NULL, cls.hInstance, NULL);
        HWND child = CreateWindowW(L"EDIT", L"", style, 0, 0, 40, 40, view, NULL, cls.hInstance, NULL);
        HWND initial = i == 2 ? panel : child;
        SetFocus(initial);
        if (!frame || !panel || !view || !child || GetFocus() != initial || GetActiveWindow() != frame) return 2;
        SetWindowPos(view, NULL, 0, 0, 0, 0, SWP_HIDEWINDOW|SWP_NOMOVE|SWP_NOSIZE|SWP_NOZORDER|SWP_NOACTIVATE);
        printf("case %d: focus %s\n", i, GetFocus() == frame ? "frame" : GetFocus() == initial ? "unchanged" : "other");
        if (GetFocus() != (i == 0 && after ? frame : initial)) ++failures;
        DestroyWindow(panel);
    }
    DestroyWindow(frame);
    return failures != 0;
}
