"""Reads and writes Radiance pictures, and looks into a round one like a lens does. Only for tests and samples."""
import numpy as np
from scipy.ndimage import map_coordinates as mc


def read(path):
    data = open(path, "rb").read()
    head, rest = data.split(b"\n\n", 1)
    size, b = rest.split(b"\n", 1)
    _, h, _, w = size.split()
    h, w, i = int(h), int(w), 0
    out = np.zeros((h, w, 4), np.uint8)
    for y in range(h):
        if b[i] != 2 or b[i + 1] != 2:
            raise ValueError("only the newer packing is read")
        i += 4
        for c in range(4):
            x = 0
            while x < w:
                n = b[i]
                i += 1
                if n > 128:
                    n -= 128
                    out[y, x : x + n, c] = b[i]
                    i += 1
                else:
                    out[y, x : x + n, c] = np.frombuffer(b, np.uint8, n, i)
                    i += n
                x += n
    e = out[..., 3].astype(int)
    return out[..., :3].astype(np.float32) * np.where(e > 0, 2.0 ** (e - 136), 0)[..., None].astype(np.float32)


def write(path, x):
    h, w = x.shape[:2]
    top = x.max(-1)
    m, e = np.frexp(np.maximum(top, 1e-20))
    k = np.where(top > 1e-20, m * 256 / np.maximum(top, 1e-20), 0)
    q = np.dstack([(x * k[..., None]).clip(0, 255).astype(np.uint8), np.where(top > 1e-20, e + 128, 0).astype(np.uint8)])
    out = bytearray(b"#?RADIANCE\nFORMAT=32-bit_rle_rgbe\n\n-Y %d +X %d\n" % (h, w))
    for y in range(h):
        out += bytes([2, 2, w >> 8, w & 255])
        for c in range(4):
            row = q[y, :, c]
            for s in range(0, w, 128):
                part = row[s : s + 128]
                out += bytes([len(part)]) + part.tobytes()
    open(path, "wb").write(out)


def look(env, yaw, pitch, wide, w, h):
    """What a lens sees that is `wide` degrees wide, turned by `yaw` and up by `pitch`."""
    H, W = env.shape[:2]
    f = w / 2 / np.tan(np.radians(wide / 2))
    y, x = np.mgrid[0:h, 0:w]
    d = np.stack([(x - w / 2 + 0.5) / f, -(y - h / 2 + 0.5) / f, np.ones((h, w))], -1)
    d /= np.linalg.norm(d, axis=-1, keepdims=True)
    c, s = np.cos(np.radians(pitch)), np.sin(np.radians(pitch))
    d = np.stack([d[..., 0], d[..., 1] * c + d[..., 2] * s, -d[..., 1] * s + d[..., 2] * c], -1)
    c, s = np.cos(np.radians(yaw)), np.sin(np.radians(yaw))
    d = np.stack([d[..., 0] * c + d[..., 2] * s, d[..., 1], -d[..., 0] * s + d[..., 2] * c], -1)
    u = (np.arctan2(d[..., 0], d[..., 2]) / (2 * np.pi) + 0.5) * W - 0.5
    v = np.arccos(d[..., 1].clip(-1, 1)) / np.pi * H - 0.5
    ring = np.concatenate([env[:, -2:], env, env[:, :2]], 1)
    at = [v.clip(0, H - 1), u + 2]
    return np.stack([mc(ring[..., i], at, order=1, mode="nearest") for i in range(3)], -1).astype(np.float32)
