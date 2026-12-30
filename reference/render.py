"""Renders all cameras on the three test scenes for the test of the engine: python reference/render.py <folder>

What is thrown like dice is left out. Each picture is a file of red, green and blue bytes, 480 by 360."""
import json
import os
import pathlib
import sys
from multiprocessing import Pool

import numpy as np

import engine
import hdr

DICE = ("cn", "grain", "jit", "dust", "scr", "leak")


def one(job):
    out, scene, camera = job
    x = hdr.read(f"test/scenes/{scene}.hdr").astype(float)
    p = {k: v for k, v in camera["p"].items() if k not in DICE}
    y = engine.shoot(x, p)
    (out / f"{scene}-{camera['id']}.rgb").write_bytes((y * 255).round().astype(np.uint8).tobytes())


if __name__ == "__main__":
    os.chdir(pathlib.Path(__file__).resolve().parent.parent)
    out = pathlib.Path(sys.argv[1])
    out.mkdir(parents=True, exist_ok=True)
    cameras = [json.loads(line) for line in open("assets/cameras.jsonl")]
    with Pool() as pool:
        pool.map(one, [(out, s, c) for s in ("day", "sea", "night") for c in cameras], chunksize=4)
