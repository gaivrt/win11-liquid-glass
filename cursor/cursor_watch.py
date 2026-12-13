"""Logs when the mouse cursors Windows has loaded stop matching the files the cursor settings point at.

    mouse watch        (or: uv run --no-project cursor_watch.py)

Leave it open. Every change is printed and appended to cursor_watch.log next to this file, with
what was in the foreground, what was under the mouse and which programs had just started.
It only reads cursor bitmaps and window / process names and never changes anything.
Restart it after installing a different cursor theme.
"""
import collections
import ctypes
import os
import time
import winreg
from ctypes import wintypes as w

user32, gdi32, kernel32 = ctypes.windll.user32, ctypes.windll.gdi32, ctypes.windll.kernel32
user32.SetProcessDPIAware()

CURSORS = {"Arrow": 32512, "IBeam": 32513, "Wait": 32514, "Crosshair": 32515, "UpArrow": 32516, "NWPen": 32631,
           "SizeNWSE": 32642, "SizeNESW": 32643, "SizeWE": 32644, "SizeNS": 32645, "SizeAll": 32646, "No": 32648,
           "Hand": 32649, "AppStarting": 32650, "Help": 32651, "Pin": 32671, "Person": 32672}
LOG = os.path.join(os.path.dirname(os.path.abspath(__file__)), "cursor_watch.log")
HISTORY = 15  # seconds of foreground windows and program starts to report with each change


class ICONINFO(ctypes.Structure):
    _fields_ = [("fIcon", w.BOOL), ("x", w.DWORD), ("y", w.DWORD), ("mask", w.HBITMAP), ("color", w.HBITMAP)]


class BITMAP(ctypes.Structure):
    _fields_ = [("t", w.LONG), ("w", w.LONG), ("h", w.LONG), ("wb", w.LONG), ("pl", w.WORD), ("bpp", w.WORD), ("bits", ctypes.c_void_p)]


class BMIH(ctypes.Structure):
    _fields_ = [("size", w.DWORD), ("w", w.LONG), ("h", w.LONG), ("planes", w.WORD), ("bpp", w.WORD), ("comp", w.DWORD),
                ("img", w.DWORD), ("xp", w.LONG), ("yp", w.LONG), ("used", w.DWORD), ("imp", w.DWORD)]


class PROCESSENTRY32W(ctypes.Structure):
    _fields_ = [("size", w.DWORD), ("usage", w.DWORD), ("pid", w.DWORD), ("heap", ctypes.c_void_p), ("module", w.DWORD),
                ("threads", w.DWORD), ("parent", w.DWORD), ("priority", w.LONG), ("flags", w.DWORD), ("exe", w.WCHAR * 260)]


user32.LoadCursorW.restype = user32.LoadImageW.restype = w.HANDLE
user32.LoadCursorW.argtypes = [w.HANDLE, ctypes.c_void_p]
user32.LoadImageW.argtypes = [w.HANDLE, w.LPCWSTR, w.UINT, ctypes.c_int, ctypes.c_int, w.UINT]
user32.GetIconInfo.argtypes = [w.HANDLE, ctypes.POINTER(ICONINFO)]
user32.GetDC.restype = w.HDC
user32.GetDC.argtypes = [w.HWND]
user32.ReleaseDC.argtypes = [w.HWND, w.HDC]
user32.GetForegroundWindow.restype = user32.WindowFromPoint.restype = user32.GetAncestor.restype = w.HWND
user32.WindowFromPoint.argtypes = [w.POINT]
user32.GetAncestor.argtypes = [w.HWND, w.UINT]
user32.GetWindowThreadProcessId.argtypes = [w.HWND, ctypes.POINTER(w.DWORD)]
user32.GetWindowTextW.argtypes = user32.GetClassNameW.argtypes = [w.HWND, w.LPWSTR, ctypes.c_int]
gdi32.GetObjectW.argtypes = [w.HANDLE, ctypes.c_int, ctypes.c_void_p]
gdi32.GetDIBits.argtypes = [w.HDC, w.HBITMAP, w.UINT, w.UINT, ctypes.c_void_p, ctypes.c_void_p, w.UINT]
gdi32.DeleteObject.argtypes = [w.HANDLE]
kernel32.CreateToolhelp32Snapshot.restype = w.HANDLE
kernel32.Process32FirstW.argtypes = kernel32.Process32NextW.argtypes = [w.HANDLE, ctypes.POINTER(PROCESSENTRY32W)]
kernel32.CloseHandle.argtypes = [w.HANDLE]


def picture(cursor):
    """The cursor's hotspot and pixels, to compare two cursors with."""
    info = ICONINFO()
    if not cursor or not user32.GetIconInfo(cursor, ctypes.byref(info)):
        return None
    parts = [info.x, info.y]
    dc = user32.GetDC(None)
    for bitmap in (info.color, info.mask):
        if bitmap:
            bm = BITMAP()
            gdi32.GetObjectW(bitmap, ctypes.sizeof(bm), ctypes.byref(bm))
            head = BMIH(ctypes.sizeof(BMIH), bm.w, -bm.h, 1, 32, 0, 0, 0, 0, 0, 0)
            pixels = ctypes.create_string_buffer(bm.w * bm.h * 4)
            gdi32.GetDIBits(dc, bitmap, 0, bm.h, pixels, ctypes.byref(head), 0)
            parts += [bm.w, bm.h, pixels.raw]
            gdi32.DeleteObject(bitmap)
    user32.ReleaseDC(None, dc)
    return tuple(parts)


def cursor_files():
    """Cursor name -> the file the Windows settings point at."""
    with winreg.OpenKey(winreg.HKEY_CURRENT_USER, r"Control Panel\Cursors") as key:
        files = {}
        for name in CURSORS:
            try:
                files[name] = os.path.expandvars(winreg.QueryValueEx(key, name)[0])
            except OSError:
                files[name] = ""
        return files


def swapped(wanted):
    """Names of the cursors Windows has loaded that differ from their files."""
    return {name for name, want in wanted.items() if picture(user32.LoadCursorW(None, CURSORS[name])) != want}


def processes():
    """pid -> (exe name, parent pid) of everything running."""
    found, entry = {}, PROCESSENTRY32W(ctypes.sizeof(PROCESSENTRY32W))
    snapshot = kernel32.CreateToolhelp32Snapshot(2, 0)  # TH32CS_SNAPPROCESS
    more = kernel32.Process32FirstW(snapshot, ctypes.byref(entry))
    while more:
        found[entry.pid] = (entry.exe, entry.parent)
        more = kernel32.Process32NextW(snapshot, ctypes.byref(entry))
    kernel32.CloseHandle(snapshot)
    return found


def window(hwnd, running):
    """'exe [window class] "title"' of a window."""
    pid, text, cls = w.DWORD(), ctypes.create_unicode_buffer(200), ctypes.create_unicode_buffer(200)
    user32.GetWindowThreadProcessId(hwnd, ctypes.byref(pid))
    user32.GetWindowTextW(hwnd, text, 200)
    user32.GetClassNameW(hwnd, cls, 200)
    return f'{running.get(pid.value, ("?",))[0]} [{cls.value}] "{text.value}"'


def log(text):
    print(text, flush=True)
    with open(LOG, "a", encoding="utf-8") as out:
        out.write(text + "\n")


def clock(when=None):
    return time.strftime("%H:%M:%S", time.localtime(when))


def main():
    files = cursor_files()
    wanted = {name: picture(user32.LoadImageW(None, path, 2, 0, 0, 0x10 | 0x40))  # IMAGE_CURSOR, from file, default size
              for name, path in files.items() if path}
    was = swapped(wanted)
    log(f"\n{time.strftime('%Y-%m-%d')} {clock()} watching {len(wanted)} cursors; "
        f"not matching their files already: {', '.join(sorted(was)) or 'none'}")
    running = processes()
    recent = collections.deque()  # (time, what happened) for the last HISTORY seconds
    front = under = None
    while True:
        time.sleep(0.5)
        now, before, running = time.time(), running, processes()
        for pid in running.keys() - before.keys():
            exe, parent = running[pid]
            recent.append((now, f"started {exe} (pid {pid}, parent {running.get(parent, ('?',))[0]})"))
        point = w.POINT()
        user32.GetCursorPos(ctypes.byref(point))
        seen = (window(user32.GetForegroundWindow(), running),
                window(user32.GetAncestor(user32.WindowFromPoint(point), 2), running))  # GA_ROOT
        if seen[0] != front:
            recent.append((now, f"foreground  {seen[0]}"))
        if seen[1] != under:
            recent.append((now, f"under mouse {seen[1]}"))
        front, under = seen
        while recent and recent[0][0] < now - HISTORY:
            recent.popleft()
        is_now = swapped(wanted)
        if is_now == was:
            continue
        log(f"\n{time.strftime('%Y-%m-%d')} {clock()} CURSORS CHANGED")
        for name in sorted(is_now - was):
            log(f"  no longer its file: {name}")
        for name in sorted(was - is_now):
            log(f"  back to its file:   {name}")
        if cursor_files() != files:
            log("  the Windows cursor settings changed too (restart this watcher)")
        log(f"  foreground now:  {front}\n  under mouse now: {under}\n  the {HISTORY} s before:")
        for when, what in recent:
            log(f"    {clock(when)} {what}")
        was = is_now


if __name__ == "__main__":
    try:
        main()
    except KeyboardInterrupt:
        pass
