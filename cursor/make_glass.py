"""把一套 Windows 光标（.cur / .ani，PNG 帧）整体调成半透明，并可注册为光标方案。

用法:
    uv run --with pillow make_glass.py <src_dir> <dst_dir> [--opacity 0.6] [--install]
"""
import argparse
import ctypes
import io
import struct
import winreg
from pathlib import Path

from PIL import Image

SCHEME = "Bibata Glass"
# 注册表值名 -> 文件名；SCHEME_ORDER 是"方案"字符串里要求的固定顺序
ROLES = {
    "Arrow": "Pointer.cur", "Help": "Help.cur", "AppStarting": "Work.ani",
    "Wait": "Busy.ani", "Crosshair": "Cross.cur", "IBeam": "Text.cur",
    "NWPen": "Handwriting.cur", "No": "Unavailable.cur", "SizeNS": "Vert.cur",
    "SizeWE": "Horz.cur", "SizeNWSE": "Dgn1.cur", "SizeNESW": "Dgn2.cur",
    "SizeAll": "Move.cur", "UpArrow": "Alternate.cur", "Hand": "Link.cur",
    "Pin": "Pin.cur", "Person": "Person.cur",
}
SCHEME_ORDER = list(ROLES)


def glass_png(png: bytes, opacity: float) -> bytes:
    img = Image.open(io.BytesIO(png)).convert("RGBA")
    img.putalpha(img.getchannel("A").point(lambda a: round(a * opacity)))
    out = io.BytesIO()
    img.save(out, "PNG")
    return out.getvalue()


def glass_cur(cur: bytes, opacity: float) -> bytes:
    _, kind, count = struct.unpack_from("<HHH", cur)
    entries, images = [], []
    for i in range(count):
        *head, size, offset = struct.unpack_from("<BBBBHHII", cur, 6 + 16 * i)
        data = cur[offset:offset + size]
        if not data.startswith(b"\x89PNG"):
            raise ValueError("只支持 PNG 帧的光标")
        entries.append(head)
        images.append(glass_png(data, opacity))
    out = bytearray(struct.pack("<HHH", 0, kind, count))
    offset = 6 + 16 * count
    for head, data in zip(entries, images):
        out += struct.pack("<BBBBHHII", *head, len(data), offset)
        offset += len(data)
    return bytes(out) + b"".join(images)


def glass_riff(chunks: bytes, opacity: float) -> bytes:
    out, pos = bytearray(), 0
    while pos + 8 <= len(chunks):
        cid, size = struct.unpack_from("<4sI", chunks, pos)
        body = chunks[pos + 8:pos + 8 + size]
        pos += 8 + size + (size & 1)
        if cid in (b"RIFF", b"LIST"):
            body = body[:4] + glass_riff(body[4:], opacity)
        elif cid == b"icon":
            body = glass_cur(body, opacity)
        out += struct.pack("<4sI", cid, len(body)) + body + b"\0" * (len(body) & 1)
    return bytes(out)


def install(dst: Path) -> None:
    paths = {role: str(dst / name) for role, name in ROLES.items()}
    with winreg.CreateKey(winreg.HKEY_CURRENT_USER, r"Control Panel\Cursors\Schemes") as key:
        winreg.SetValueEx(key, SCHEME, 0, winreg.REG_SZ, ",".join(paths[r] for r in SCHEME_ORDER))
    with winreg.CreateKey(winreg.HKEY_CURRENT_USER, r"Control Panel\Cursors") as key:
        winreg.SetValueEx(key, "", 0, winreg.REG_SZ, SCHEME)
        winreg.SetValueEx(key, "Scheme Source", 0, winreg.REG_DWORD, 1)
        for role, path in paths.items():
            winreg.SetValueEx(key, role, 0, winreg.REG_EXPAND_SZ, path)
    ctypes.windll.user32.SystemParametersInfoW(0x57, 0, None, 0x03)  # SPI_SETCURSORS


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("src", type=Path)
    ap.add_argument("dst", type=Path)
    ap.add_argument("--opacity", type=float, default=0.6)
    ap.add_argument("--install", action="store_true")
    args = ap.parse_args()

    args.dst.mkdir(parents=True, exist_ok=True)
    for name in sorted(set(ROLES.values())):
        raw = (args.src / name).read_bytes()
        fn = glass_cur if name.endswith(".cur") else glass_riff
        (args.dst / name).write_bytes(fn(raw, args.opacity))
    if args.install:
        install(args.dst)


if __name__ == "__main__":
    main()
