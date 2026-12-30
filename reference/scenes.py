"""Makes the three test scenes from round pictures of Poly Haven (CC0): python reference/scenes.py <folder with the .hdr files>"""
import sys

import numpy as np

import hdr

SCENES = {
    "day": ("san_giuseppe_bridge_2k.hdr", 178, 2, 78, 0.18),
    "sea": ("venice_sunset_1k.hdr", 0, -4, 82, 0.16),
    "night": ("moonless_golf_1k.hdr", 178, -4, 84, 0.035),
}
if __name__ == "__main__":
    for name, (file, yaw, pitch, wide, grey) in SCENES.items():
        x = hdr.look(hdr.read(f"{sys.argv[1]}/{file}"), yaw, pitch, wide, 480, 360)
        x *= grey / np.exp(np.log(x @ np.array([0.2126, 0.7152, 0.0722]) + 1e-5).mean())
        hdr.write(f"test/scenes/{name}.hdr", x.clip(0, 60))
