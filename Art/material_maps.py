"""Tileable grain maps for the application. Red and green: slope. Blue: height.

blender -b --factory-startup -P Art/material_maps.py
"""

import struct
import zlib
from pathlib import Path

import numpy as np

N = 512
OUT = Path(__file__).resolve().parent.parent / "Sources/GolfApp/Resources"
rng = np.random.default_rng(1974)
Y, X = np.mgrid[0:N, 0:N] / N


def band(low, high):
    """Noise limited to wavelengths between two counts of waves per tile."""
    f = np.hypot(*np.meshgrid(np.fft.fftfreq(N, 1 / N), np.fft.fftfreq(N, 1 / N)))
    keep = np.exp(-((f / high) ** 4)) * (1 - np.exp(-((f / low) ** 4)))
    field = np.fft.ifft2(np.fft.fft2(rng.normal(size=(N, N))) * keep).real
    return field / field.std()


def cells(count, warp):
    """Distance to the border between irregular cells, and one random value per cell."""
    seeds = rng.random((count, count, 2))
    tone = rng.random((count, count))
    x = X * count + warp * band(2, count)
    y = Y * count + warp * band(2, count)
    near = np.full((N, N), 9.0)
    second = near.copy()
    shade = np.zeros((N, N))
    for j in range(-2, 3):
        for i in range(-2, 3):
            cx, cy = np.floor(x) + i, np.floor(y) + j
            a, b = cy.astype(int) % count, cx.astype(int) % count
            d = np.hypot(cx + seeds[a, b, 0] - x, cy + seeds[a, b, 1] - y)
            closer = d < near
            second = np.where(closer, near, np.minimum(second, d))
            shade = np.where(closer, tone[a, b], shade)
            near = np.where(closer, d, near)
    return second - near, shade


def dome(count, warp, valley):
    edge, tone = cells(count, warp)
    t = np.clip(edge / valley, 0, 1)
    return (1 - (1 - t) ** 2) * (0.82 + 0.18 * tone)


def twill(count):
    """Two under two weave with a round, twisted yarn."""
    u, v = X * count, Y * count
    i, j = np.floor(u), np.floor(v)
    over = ((i + j) % 4 < 2).astype(float)
    a, b = u - i - 0.5, v - j - 0.5
    along = np.where(over > 0, b, a)
    across = np.where(over > 0, a, b)
    crown = np.sqrt(np.clip(1 - (across * 1.9) ** 2, 0, 1)) * (0.72 + 0.28 * np.cos(along * np.pi))
    strand = 0.10 * np.sin((along * 1.6 + across * 2.2) * 2 * np.pi * 2)
    return crown + strand * crown + 0.04 * band(60, 200)


def save(name, height):
    height = (height - height.min()) / np.ptp(height)
    gx = np.roll(height, -1, 1) - np.roll(height, 1, 1)
    gy = np.roll(height, -1, 0) - np.roll(height, 1, 0)
    reach = 3 * np.sqrt((gx**2 + gy**2).mean() / 2)
    gx, gy = gx / reach, gy / reach
    rgb = np.stack([0.5 + 0.5 * np.clip(gx, -1, 1), 0.5 + 0.5 * np.clip(gy, -1, 1), height], -1)
    raw = np.pad((rgb * 255 + 0.5).astype(np.uint8).reshape(N, -1), ((0, 0), (1, 0))).tobytes()

    def chunk(kind, data):
        return struct.pack(">I", len(data)) + kind + data + struct.pack(">I", zlib.crc32(kind + data))

    head = struct.pack(">IIBBBBB", N, N, 8, 2, 0, 0, 0)
    png = b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", head) + chunk(b"IDAT", zlib.compress(raw, 9)) + chunk(b"IEND", b"")
    (OUT / f"Material{name}.png").write_bytes(png)


save("Sand", band(30, 85) + 0.4 * band(8, 30))
save("Pebble", dome(40, 0.16, 0.42) + 0.03 * band(60, 160))
save("Hide", dome(64, 0.34, 0.30) + 0.10 * band(6, 40) + 0.05 * band(80, 180))
save("Twill", twill(48))
save("Pile", 0.6 * band(14, 44) + 0.7 * band(60, 190))
