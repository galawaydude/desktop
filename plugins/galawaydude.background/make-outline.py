#!/usr/bin/env python3
"""Outline maps for the wallpaper transition (shaders/wallfx.frag, mode 1).

Adapted from pocket-dots' ~/.local/bin/wallfx (GPL-3.0,
https://github.com/diegoMalagrida/pocket-dots). The character is cut out of a
wallpaper (BiRefNet, through rembg) and the maps say how far each pixel is
from its silhouette, where along the outline each point is (so the line is
drawn like a pen stroke), and in what order the rest of the picture arrives.

    uv run --python 3.12 --with "rembg[cpu]" --with opencv-python-headless \
        --with numpy --with pillow make-outline.py IMAGE_OR_DIR...

Writes outline/<id>-campo.png and outline/<id>-linea.png next to this script
and lists them in outline/index.json by wallpaper file name, which is what the
background plugin looks up. A wallpaper without a clear character gets no
entry and keeps the contagion transition. --force redoes known ones.
"""
import hashlib
import json
import os
import sys

import cv2
import numpy as np
from PIL import Image

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(HERE, "outline")
CACHE = os.path.join(os.path.expanduser("~"), ".cache", "omarchy-wallfx")
FIELD_MAX = 1280    # long side of an outline map (the shader interpolates it)
SD_RANGE = 16.0     # signed distance stored in +-16 map pixels around the outline
WIDE = 48.0
EXTS = (".jpg", ".jpeg", ".png", ".webp")

_session = None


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


def key(img):
    st = os.stat(img)
    return hashlib.sha1(f"{os.path.basename(img)}|{st.st_size}".encode()).hexdigest()[:16]


def cutout(im):
    global _session
    os.environ.setdefault("U2NET_HOME", os.path.join(CACHE, "models"))
    from rembg import new_session, remove
    if _session is None:
        _session = new_session("birefnet-general-lite", providers=["CPUExecutionProvider"])
    return remove(im, session=_session, only_mask=True)


def outline(img, force=False):
    """The map id for IMG, or None when it has no clear character."""
    os.makedirs(OUT, exist_ok=True)
    os.makedirs(os.path.join(CACHE, "masks"), exist_ok=True)
    k = key(img)
    base = os.path.join(OUT, k)
    meta_path = os.path.join(CACHE, "masks", k + ".json")
    if not force and os.path.exists(meta_path):
        meta = json.load(open(meta_path))
        if not meta.get("ok"):
            return None
        if os.path.exists(base + "-campo.png") and os.path.exists(base + "-linea.png"):
            return k

    im = Image.open(img).convert("RGB")
    im.thumbnail((FIELD_MAX, FIELD_MAX))
    # The cut-out is the slow part and does not depend on how the maps are
    # drawn: it is kept, so redrawing the maps does not redo it.
    mask_path = os.path.join(CACHE, "masks", k + ".png")
    if os.path.exists(mask_path):
        mask = Image.open(mask_path).convert("L")
    else:
        mask = cutout(im).convert("L")
        mask.save(mask_path)
    m = np.asarray(mask.resize(im.size), np.float32) / 255.0
    h, w = m.shape
    b = (m > 0.5).astype(np.uint8)
    # Specks of foreground: out. They would be drawn as dots all over the screen.
    n, lab, stats, _ = cv2.connectedComponentsWithStats(b, connectivity=8)
    keep = np.zeros(n, bool)
    keep[1:] = stats[1:, cv2.CC_STAT_AREA] >= 0.002 * w * h
    b = keep[lab].astype(np.uint8)
    cover = float(b.mean())
    unsure = float(((m > 0.1) & (m < 0.9)).mean())
    # A character takes part of the picture, not almost all of it nor a crumb,
    # and the model is sure about it.
    ok = 0.008 <= cover <= 0.72 and unsure <= 0.06
    meta = {"img": img, "ok": ok, "cover": round(cover, 3), "unsure": round(unsure, 3), "w": w, "h": h}
    if not ok:
        json.dump(meta, open(meta_path, "w"))
        return None

    din = cv2.distanceTransform(b, cv2.DIST_L2, 5)
    dout = cv2.distanceTransform(1 - b, cv2.DIST_L2, 5)
    sd = dout - din                                   # > 0 outside the character

    # Inwards: 0 on the silhouette, 1 at its deepest point.
    inner = np.clip(din / max(np.percentile(din[b > 0], 99), 1.0), 0, 1)

    # Outwards: distance to the character, roughened with noise so the front
    # is not a perfect offset of the silhouette, then ranked by area.
    rng = np.random.default_rng(int(k[:8], 16))
    noise = (0.6 * value_noise(rng, w, h, w / 9.0) + 0.4 * value_noise(rng, w, h, w / 28.0))
    warped = dout * (0.75 + 0.5 * noise) + noise * 0.08 * max(w, h)
    outside = b == 0
    order = np.zeros((h, w), np.float32)
    vals = warped[outside]
    r = np.empty(vals.size)
    r[np.argsort(vals, kind="stable")] = np.arange(vals.size)
    order[outside] = r / max(vals.size - 1, 1)

    # Along the outline: every contour is drawn from its top point, with two
    # pens going round in opposite directions that meet at the far side.
    edge = np.zeros((h, w), np.uint8)
    param_at = np.zeros((h, w), np.float32)
    contours, _ = cv2.findContours(b, cv2.RETR_LIST, cv2.CHAIN_APPROX_NONE)
    for c in contours:
        if len(c) < 40 or abs(cv2.contourArea(c)) < 0.0008 * w * h:
            continue
        c = c[:, 0, :]
        seg = np.sqrt((np.diff(c, axis=0, append=c[:1]) ** 2).sum(1))
        s = np.concatenate([[0], np.cumsum(seg)[:-1]])
        L = s[-1] + seg[-1]
        s = (s - s[np.argmin(c[:, 1])]) % L
        p = np.minimum(s, L - s) / (L / 2)
        # Where the character runs off the picture its contour runs along the
        # border, and that is not an outline: no line there.
        p[(c[:, 0] <= 1) | (c[:, 0] >= w - 2) | (c[:, 1] <= 1) | (c[:, 1] >= h - 2)] = -1
        edge[c[:, 1], c[:, 0]] = 1
        param_at[c[:, 1], c[:, 0]] = p
    line = np.zeros((h, w), np.uint8)
    if edge.any():
        _, labels = cv2.distanceTransformWithLabels(1 - edge, cv2.DIST_L2, 5,
                                                    labelType=cv2.DIST_LABEL_PIXEL)
        ys, xs = np.nonzero(edge)
        table = np.concatenate([[0], param_at[ys, xs]])
        near = np.abs(sd) < SD_RANGE
        v = table[labels[near]]
        line[near] = np.where(v < 0, 0, np.clip(v * 255, 1, 255)).astype(np.uint8)

    # No alpha channel on purpose: Qt premultiplies and would wreck the numbers.
    rgb = np.zeros((h, w, 3), np.uint8)
    rgb[..., 0] = np.clip(dout / WIDE * 255, 0, 255)
    rgb[..., 1] = np.clip(inner * 255, 0, 255)
    rgb[..., 2] = np.clip((sd + SD_RANGE) / (2 * SD_RANGE) * 255, 0, 255)
    smooth = cv2.GaussianBlur(order.astype(np.float32), (0, 0), 4.0)
    q = np.clip(smooth * 65535.0 + 0.5, 0, 65535).astype(np.uint16)
    linea = np.zeros((h, w, 3), np.uint8)
    linea[..., 0] = line
    linea[..., 1] = q >> 8
    linea[..., 2] = q & 255
    for suffix, arr in (("-campo.png", rgb), ("-linea.png", linea)):
        tmp = f"{base}{suffix}.{os.getpid()}.tmp.png"
        Image.fromarray(arr, "RGB").save(tmp)
        os.replace(tmp, base + suffix)
    json.dump(meta, open(meta_path, "w"))
    return k


def main(argv):
    force = "--force" in argv
    paths = []
    for a in argv:
        if a.startswith("--"):
            continue
        if os.path.isdir(a):
            paths += [os.path.join(a, n) for n in sorted(os.listdir(a)) if n.lower().endswith(EXTS)]
        elif os.path.isfile(a):
            paths.append(a)
    if not paths:
        print(__doc__)
        return 1
    os.makedirs(OUT, exist_ok=True)
    index_path = os.path.join(OUT, "index.json")
    try:
        index = json.load(open(index_path))
    except (OSError, ValueError):
        index = {}
    for p in paths:
        name = os.path.basename(p)
        try:
            k = outline(os.path.realpath(p), force)
        except Exception as e:                    # one bad file must not stop the rest
            print(f"error     {name}: {e}", file=sys.stderr, flush=True)
            continue
        if k:
            index[name] = k
        else:
            index.pop(name, None)
        print(("outline   " if k else "contagion ") + name, flush=True)
        # Written in place: the plugin watches this file.
        with open(index_path, "w") as f:
            json.dump(index, f, indent=1, sort_keys=True)
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
