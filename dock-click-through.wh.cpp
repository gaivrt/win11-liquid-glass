// ==WindhawkMod==
// @id              dock-click-through
// @name            Dock Click-Through
// @description     Clips the taskbar window to the Dock and the tray, so the transparent rest of it lets clicks through
// @version         1.1.0
// @author          GAIVR
// @include         explorer.exe
// @architecture    x86-64
// @compilerOptions -lgdi32
// ==/WindhawkMod==

// ==WindhawkModReadme==
/*
For a taskbar styled as a centred Dock plus a tray capsule (Taskbar Styler,
DockLike theme): the taskbar window still spans the whole screen width, so its
transparent parts swallow clicks. This mod gives the primary taskbar window a
region made of two full-height columns, the Dock and the tray; everything else
stops being part of the window.

- While the taskbar is slid off screen (auto-hide) it has no region, so touching
  the screen edge anywhere still brings it back.
- A region the mod did not set is never replaced. Secondary taskbars are left
  alone: explorer clips those itself while they are hidden, and their clock has
  no window to measure.
- While the region is set, a click-through, practically invisible window right
  behind the taskbar is repainted ten times a second. Without it the Dock's glass
  can go on blurring a picture of a window that has just closed behind it (a white
  band along the top) until the taskbar hides and comes back.
- Unloading the mod removes the region.
*/
// ==/WindhawkModReadme==

#include <windows.h>

// Columns to keep, in taskbar-window coordinates. height == 0 means "no region".
struct Clip {
    int dockLeft, dockRight, trayLeft, trayRight, height;
    bool operator==(const Clip&) const = default;
};

static HANDLE g_stop, g_thread;
static HWND g_taskbar;    // the window g_applied belongs to
static Clip g_applied;    // the region this mod has set on it
static HWND g_refresher;  // see Refresh

static bool ChildRect(HWND parent, PCWSTR className, RECT* rc) {
    HWND child = FindWindowEx(parent, nullptr, className, nullptr);
    return child && GetWindowRect(child, rc) && rc->right > rc->left;
}

static Clip WantedClip(HWND taskbar) {
    RECT wnd, start, tray, onScreen;
    MONITORINFO mi{sizeof(mi)};
    if (!GetWindowRect(taskbar, &wnd) ||
        !GetMonitorInfo(MonitorFromWindow(taskbar, MONITOR_DEFAULTTONEAREST), &mi) ||
        !ChildRect(taskbar, L"Start", &start) ||
        !ChildRect(taskbar, L"TrayNotifyWnd", &tray)) {
        return {};
    }

    // Hidden or sliding: keep the whole window.
    if (!IntersectRect(&onScreen, &wnd, &mi.rcMonitor) || !EqualRect(&onScreen, &wnd)) {
        return {};
    }

    // The Dock is centred in the taskbar and the "Start" window's left edge
    // follows the Dock's left edge, so the right edge is its mirror image.
    // (The task list window, MSTaskSwWClass, is narrower than the Dock.)
    int pad = MulDiv(14, GetDpiForWindow(taskbar), 96);
    int dockLeft = start.left - pad;
    int dockRight = wnd.left + wnd.right - start.left + pad;
    if (dockLeft < wnd.left || dockLeft >= dockRight ||
        tray.left < wnd.left || tray.right > wnd.right) {
        return {};
    }

    return {dockLeft - wnd.left, dockRight - wnd.left,
            tray.left - wnd.left, tray.right - wnd.left, wnd.bottom - wnd.top};
}

static void Apply(HWND window, const Clip& clip) {
    HRGN region = nullptr;
    if (clip.height) {
        region = CreateRectRgn(clip.dockLeft, 0, clip.dockRight, clip.height);
        HRGN tray = CreateRectRgn(clip.trayLeft, 0, clip.trayRight, clip.height);
        CombineRgn(region, region, tray, RGN_OR);
        DeleteObject(tray);
    }
    // On success the system owns the region.
    if (!SetWindowRgn(window, region, TRUE) && region) {
        DeleteObject(region);
    }
}

// After a window behind the Dock closes, the glass can go on showing a blurred
// picture of it until the taskbar hides and comes back. Repainting a window right
// behind the clipped taskbar on every tick makes DWM sample the backdrop again.
// That window is click-through and 1/255 opaque, and only there while the region is.
static void Refresh() {
    static Clip shown;
    if (!g_refresher) {
        return;  // RedrawWindow(nullptr, ...) would repaint the whole desktop
    }
    if (g_applied != shown) {
        RECT wnd;
        shown = GetWindowRect(g_taskbar, &wnd) ? g_applied : Clip{};
        if (!shown.height) {
            ShowWindow(g_refresher, SW_HIDE);
            return;
        }
        Apply(g_refresher, shown);
        SetWindowPos(g_refresher, g_taskbar, wnd.left, wnd.top, wnd.right - wnd.left,
                     wnd.bottom - wnd.top, SWP_NOACTIVATE | SWP_SHOWWINDOW);
    }
    if (shown.height) {
        RedrawWindow(g_refresher, nullptr, nullptr, RDW_INVALIDATE | RDW_UPDATENOW);
    }
}

// False once the mod is unloading. The messages are g_refresher's.
static bool WaitForTick() {
    DWORD wait = MsgWaitForMultipleObjects(1, &g_stop, FALSE, 100, QS_ALLINPUT);
    for (MSG msg; PeekMessage(&msg, nullptr, 0, 0, PM_REMOVE);) {
        DispatchMessage(&msg);
    }
    return wait == WAIT_TIMEOUT || wait == WAIT_OBJECT_0 + 1;
}

static DWORD WINAPI Worker(void*) {
    SetThreadDpiAwarenessContext(DPI_AWARENESS_CONTEXT_PER_MONITOR_AWARE_V2);
    HRGN probe = CreateRectRgn(0, 0, 0, 0);
    g_refresher = CreateWindowEx(
        WS_EX_LAYERED | WS_EX_TRANSPARENT | WS_EX_NOACTIVATE | WS_EX_TOOLWINDOW | WS_EX_TOPMOST,
        L"Static", nullptr, WS_POPUP | SS_BLACKRECT, 0, 0, 0, 0, nullptr, nullptr, nullptr, nullptr);
    SetLayeredWindowAttributes(g_refresher, 0, 1, LWA_ALPHA);

    for (; WaitForTick(); Refresh()) {  // Refresh also runs after a `continue`
        HWND taskbar = FindWindow(L"Shell_TrayWnd", nullptr);
        DWORD pid = 0;
        if (!taskbar || !GetWindowThreadProcessId(taskbar, &pid) || pid != GetCurrentProcessId()) {
            continue;
        }
        if (taskbar != g_taskbar) {
            g_taskbar = taskbar;
            g_applied = {};
        }

        if (GetWindowRgn(taskbar, probe) == ERROR) {
            g_applied = {};  // no region now, whatever we set before
        } else if (!g_applied.height) {
            continue;  // a region that isn't ours
        }

        Clip wanted = WantedClip(taskbar);
        if (wanted != g_applied) {
            Apply(taskbar, wanted);
            g_applied = wanted;
        }
    }

    DestroyWindow(g_refresher);
    DeleteObject(probe);
    return 0;
}

BOOL Wh_ModInit() {
    g_stop = CreateEvent(nullptr, TRUE, FALSE, nullptr);
    g_thread = CreateThread(nullptr, 0, Worker, nullptr, 0, nullptr);
    return g_thread != nullptr;
}

void Wh_ModUninit() {
    SetEvent(g_stop);
    WaitForSingleObject(g_thread, INFINITE);
    CloseHandle(g_thread);
    CloseHandle(g_stop);

    if (g_applied.height && IsWindow(g_taskbar)) {
        SetWindowRgn(g_taskbar, nullptr, TRUE);
    }
}
