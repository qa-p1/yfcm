"""Cuts the pictures for the samples of the shelf out of free ones (CC0), and writes them as photos of a phone would be:

python reference/samples.py <folder> writes assets/samples/*.jpg. The folder holds the round pictures of Poly Haven as they
are in the repository of three.js (examples/textures/equirectangular), and coffee.png and chelsea.png of scikit-image.
"""
import io
import re
import sys

import numpy as np
from PIL import Image

import hdr

# name: file, where to look, how wide, how bright the middle is, how many pixels it is worth
VIEWS = {
    "canal": ("san_giuseppe_bridge_2k.hdr", -66, 1, 82, 0.18, 1040),
    "lane": ("san_giuseppe_bridge_2k.hdr", 170, 4, 80, 0.18, 1040),
    "house": ("san_giuseppe_bridge_2k.hdr", 86, 8, 76, 0.18, 1040),
    "sunset": ("venice_sunset_1k.hdr", 30, -3, 84, 0.15, 800),
    "beach": ("blouberg_sunrise_2_1k.hdr", -4, 2, 92, 0.2, 800),
    "meadow": ("spruit_sunrise_4k.hdr.jpg", -62, -2, 58, 0.17, 1200),
    "morning": ("spruit_sunrise_4k.hdr.jpg", 4, -5, 66, 0.14, 1200),
    "night": ("moonless_golf_2k.hdr.jpg", 48, 7, 52, 0.045, 900),
    "hall": ("royal_esplanade_2k.hdr.jpg", -68, 10, 82, 0.15, 1040),
    "bridge": ("pedestrian_overpass_1k.hdr", 88, 8, 84, 0.17, 860),
}


def gained(path):
    """A finished JPEG with a second one inside that says how much light each place really had."""
    data = open(path, "rb").read()
    at = [m.start() for m in re.finditer(b"\xff\xd8\xff", data)]
    base = np.asarray(Image.open(io.BytesIO(data[: at[1]])).convert("RGB")) / 255.0
    gain = Image.open(io.BytesIO(data[at[1] :])).convert("RGB")
    gain = np.asarray(gain.resize((base.shape[1], base.shape[0]), Image.BICUBIC)) / 255.0
    said = lambda k: float(re.findall(f'hdrgm:{k}="([^"]*)"'.encode(), data)[-1])
    light = np.where(base <= 0.04045, base / 12.92, ((base + 0.055) / 1.055) ** 2.4)
    by = said("GainMapMin") + (said("GainMapMax") - said("GainMapMin")) * gain ** (1 / said("Gamma"))
    return ((light + said("OffsetSDR")) * 2**by - said("OffsetHDR")).clip(0).astype(np.float32)


def film(x):
    # The curve of the engine. It is turned back when a sample is made, so lamps and the sun keep their light.
    return ((x * (2.51 * x + 0.03)) / (x * (2.43 * x + 0.59) + 0.14)).clip(0, 1) ** (1 / 2.2)


def save(name, v):
    Image.fromarray((v * 255 + 0.5).astype(np.uint8)).save(f"assets/samples/{name}.jpg", quality=88, optimize=True)


if __name__ == "__main__":
    folder, kept = sys.argv[1], {}
    for name, (file, yaw, pitch, wide, grey, size) in VIEWS.items():
        if file not in kept:
            kept = {file: gained(f"{folder}/{file}") if file.endswith(".jpg") else hdr.read(f"{folder}/{file}")}
        x = hdr.look(kept[file], yaw, pitch, wide, size, size * 3 // 4)
        x *= grey / np.exp(np.log(x @ np.array([0.2126, 0.7152, 0.0722]) + 1e-5).mean())
        save(name, film(x))
    for name, file in (("coffee", "coffee.png"), ("cat", "chelsea.png")):
        i = Image.open(f"{folder}/{file}").convert("RGB")
        w = min(i.width, i.height * 4 // 3)
        h = w * 3 // 4
        left, top = (i.width - w) // 2, (i.height - h) // 2
        i = i.crop((left, top, left + w, top + h)).resize((800, 600), Image.LANCZOS)
        save(name, np.asarray(i) / 255.0)
