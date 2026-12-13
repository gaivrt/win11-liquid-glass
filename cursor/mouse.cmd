@echo off
rem mouse        reload the mouse cursors from the Windows settings (brings your cursor theme back)
rem mouse watch  log what is running whenever the cursors get swapped; leave the window open
rem Keep this file next to cursor_watch.py and put the folder on PATH.
if /i "%~1"=="watch" (
    uv run --no-project "%~dp0cursor_watch.py"
    exit /b
)
powershell -NoProfile -Command "Add-Type -Namespace W -Name C -MemberDefinition '[DllImport(\"user32.dll\")] public static extern bool SystemParametersInfo(uint a, uint b, IntPtr c, uint d);'; [void][W.C]::SystemParametersInfo(0x57, 0, [IntPtr]::Zero, 0)"
