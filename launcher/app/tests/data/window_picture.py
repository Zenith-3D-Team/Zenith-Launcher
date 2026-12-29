"""A picture of a window with the windows in it, also off the screen: window_picture.py <hwnd> <out.png>. Prints its
child windows' places. Windows only; for tests/player_shots.gd, whose video isn't drawn by Godot."""
import ctypes
import ctypes.wintypes as w
import struct
import sys
import zlib

u, g = ctypes.windll.user32, ctypes.windll.gdi32
u.SetProcessDpiAwarenessContext(ctypes.c_void_p(-4))
for f in (u.GetWindowDC, g.CreateCompatibleDC, g.CreateCompatibleBitmap, g.SelectObject):
    f.restype = ctypes.c_void_p
top = ctypes.c_void_p(int(sys.argv[1]))
r = w.RECT()
u.GetWindowRect(top, ctypes.byref(r))
wide, high = r.right - r.left, r.bottom - r.top
at = w.POINT(0, 0)
u.ClientToScreen(top, ctypes.byref(at))


@ctypes.WINFUNCTYPE(w.BOOL, ctypes.c_void_p, ctypes.c_void_p)
def child(hwnd, _):
    name, c = ctypes.create_unicode_buffer(80), w.RECT()
    u.GetClassNameW(ctypes.c_void_p(hwnd), name, 80)
    u.GetWindowRect(ctypes.c_void_p(hwnd), ctypes.byref(c))
    print("child", name.value, c.left - at.x, c.top - at.y, c.right - c.left, c.bottom - c.top, "shown" if u.IsWindowVisible(ctypes.c_void_p(hwnd)) else "hidden")
    return True


u.EnumChildWindows(top, child, None)
screen = ctypes.c_void_p(u.GetWindowDC(top))
dc = ctypes.c_void_p(g.CreateCompatibleDC(screen))
bitmap = ctypes.c_void_p(g.CreateCompatibleBitmap(screen, wide, high))
g.SelectObject(dc, bitmap)
print("drawn", u.PrintWindow(top, dc, 2))  # PW_RENDERFULLCONTENT
head = struct.pack("<IiiHHIIiiII", 40, wide, -high, 1, 32, 0, 0, 0, 0, 0, 0)
bits = ctypes.create_string_buffer(wide * high * 4)
g.GetDIBits(dc, bitmap, 0, high, bits, ctypes.create_string_buffer(head, 40), 0)
rgb = bytearray(wide * high * 3)
rgb[0::3], rgb[1::3], rgb[2::3] = bits.raw[2::4], bits.raw[1::4], bits.raw[0::4]
rows = b"".join(b"\0" + bytes(rgb[y * wide * 3:(y + 1) * wide * 3]) for y in range(high))


def part(kind, data):
    return struct.pack(">I", len(data)) + kind + data + struct.pack(">I", zlib.crc32(kind + data))


with open(sys.argv[2], "wb") as f:
    f.write(b"\x89PNG\r\n\x1a\n" + part(b"IHDR", struct.pack(">IIBBBBB", wide, high, 8, 2, 0, 0, 0)) + part(b"IDAT", zlib.compress(rows, 6)) + part(b"IEND", b""))
