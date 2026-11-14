#!/usr/bin/env python3
"""Contagion maps for the wallpaper transition (shaders/wallfx.frag).

Adapted from pocket-dots' ~/.local/bin/wallfx (GPL-3.0,
https://github.com/diegoMalagrida/pocket-dots). Each map says WHEN every 4 px
cell flips to the new wallpaper: colonies land at random places and eat
outwards along a noise field (Dijkstra), ranked so area grows evenly.

    uv run --with numpy --with pillow make-maps.py [OUT_DIR] [COUNT]

Writes spread-N.png (arrival, R high / G low) and spread-N-liso.png (its
blurred twin, G high / B low, for the glow riding the front).
"""
import heapq
import os
import random
import sys

import numpy as np
from PIL import Image

W, H = 480, 270

_STEPS = [(-1, 0, 1.0), (1, 0, 1.0), (0, -1, 1.0), (0, 1, 1.0),
          (-1, -1, 1.4142), (1, -1, 1.4142), (-1, 1, 1.4142), (1, 1, 1.4142)]


def value_noise(rng, w, h, scale):
    nx, ny = int(w / scale) + 3, int(h / scale) + 3
    lat = rng.random((ny, nx))
    xs, ys = np.arange(w) / scale, np.arange(h) / scale
    ix, iy = xs.astype(int), ys.astype(int)
    fx, fy = xs - ix, ys - iy
    fx, fy = fx * fx * (3 - 2 * fx), fy * fy * (3 - 2 * fy)
    top = lat[iy][:, ix] * (1 - fx) + lat[iy][:, ix + 1] * fx
    bot = lat[iy + 1][:, ix] * (1 - fx) + lat[iy + 1][:, ix + 1] * fx
    return top * (1 - fy)[:, None] + bot * fy[:, None]


def blur(a, sigma):
    r = int(3 * sigma) + 1
    x = np.arange(-r, r + 1)
    k = np.exp(-x * x / (2.0 * sigma * sigma))
    k /= k.sum()
    a = np.pad(a, r, mode="edge")
    a = sum(k[i] * a[:, i:i + a.shape[1] - 2 * r] for i in range(2 * r + 1))
    a = sum(k[i] * a[i:i + a.shape[0] - 2 * r, :] for i in range(2 * r + 1))
    return a


def arrival(cost, seeds, w, h):
    inf = float("inf")
    arr = [inf] * (w * h)
    heap = []
    for i, t0 in seeds:
        arr[i] = t0
        heap.append((t0, i))
    heapq.heapify(heap)
    while heap:
        t, i = heapq.heappop(heap)
        if t != arr[i]:
            continue
        x, y = i % w, i // w
        ci = cost[i]
        for dx, dy, d in _STEPS:
            nx, ny = x + dx, y + dy
            if 0 <= nx < w and 0 <= ny < h:
                j = ny * w + nx
                cand = t + (ci + cost[j]) * 0.5 * d
                if cand < arr[j]:
                    arr[j] = cand
                    heapq.heappush(heap, (cand, j))
    return arr


def contagion_map(seed, w=W, h=H):
    rng = np.random.default_rng(seed)
    n = (0.52 * value_noise(rng, w, h, rng.uniform(18, 65))
         + 0.30 * value_noise(rng, w, h, rng.uniform(7, 20))
         + 0.18 * value_noise(rng, w, h, rng.uniform(2, 6)))
    cost = 0.12 + np.exp(rng.uniform(5, 9) * (n - 0.5)) + rng.uniform(0.15, 0.65) * rng.random((h, w))
    cost = cost.ravel().tolist()
    seeds = []
    for _ in range(int(rng.integers(6, 13))):
        x, y = int(rng.uniform(0.06, 0.94) * w), int(rng.uniform(0.08, 0.92) * h)
        seeds.append((y * w + x, float(rng.uniform(0, (w * h) ** 0.5 * 0.12))))
    a = np.array(arrival(cost, seeds, w, h))
    rank = np.empty(a.size)
    rank[np.argsort(a, kind="stable")] = np.arange(a.size)
    return (rank / (a.size - 1) * 65535).astype(np.uint16).reshape((h, w))


def write_pair(path, liso, a):
    h, w = a.shape
    # No alpha channel on purpose: Qt premultiplies and would wreck the numbers.
    rgb = np.zeros((h, w, 3), np.uint8)
    rgb[..., 0] = a >> 8
    rgb[..., 1] = a & 255
    smooth = blur(a.astype(np.float64) / 65535.0, 2.5)
    q = np.clip(smooth * 65535.0 + 0.5, 0, 65535).astype(np.uint16)
    rgb2 = np.zeros((h, w, 3), np.uint8)
    rgb2[..., 1] = q >> 8
    rgb2[..., 2] = q & 255
    Image.fromarray(rgb, "RGB").save(path)
    Image.fromarray(rgb2, "RGB").save(liso)


if __name__ == "__main__":
    out = sys.argv[1] if len(sys.argv) > 1 else os.path.join(os.path.dirname(os.path.abspath(__file__)), "maps")
    count = int(sys.argv[2]) if len(sys.argv) > 2 else 12
    os.makedirs(out, exist_ok=True)
    for k in range(count):
        write_pair(os.path.join(out, f"spread-{k}.png"), os.path.join(out, f"spread-{k}-liso.png"),
                   contagion_map(random.randrange(1 << 30)))
        print(f"spread-{k}")
