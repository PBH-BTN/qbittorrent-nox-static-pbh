"""Render a small original shield icon as the two fnOS package PNG sizes."""
import pathlib
import struct
import sys
import zlib


def chunk(kind, payload):
    return struct.pack(">I", len(payload)) + kind + payload + struct.pack(
        ">I", zlib.crc32(kind + payload)
    )


for size, filename in ((64, "ICON.PNG"), (256, "ICON_256.PNG")):
    rows = bytearray()
    for y in range(size):
        rows.append(0)
        for x in range(size):
            nx, ny = x / size, y / size
            shield = 0.15 < ny < 0.86 and abs(nx - 0.5) < min(
                0.33, (0.9 - ny) * 0.65
            )
            rows.extend((45, 155, 210, 255) if shield else (20, 38, 58, 255))
    png = b"\x89PNG\r\n\x1a\n"
    png += chunk(b"IHDR", struct.pack(">IIBBBBB", size, size, 8, 6, 0, 0, 0))
    png += chunk(b"IDAT", zlib.compress(rows))
    png += chunk(b"IEND", b"")
    (pathlib.Path(sys.argv[1]) / filename).write_bytes(png)
