"""Writes the numbers that rust/core is tested against: python reference/golden.py"""
import json
import pathlib

import numpy as np

import engine
import hdr
import steal

OUT = pathlib.Path("rust/core/tests/golden")


def r(x):
    return [round(float(v), 6) for v in np.asarray(x).ravel()]


def small(x, w, h):
    H, W = x.shape[:2]
    return x[: H // h * h, : W // w * w].reshape(h, H // h, w, W // w, 3).mean((1, 3))


if __name__ == "__main__":
    OUT.mkdir(parents=True, exist_ok=True)
    rng = np.random.default_rng(7)
    grid = np.array([[i, j, k] for i in (0, 0.5, 1) for j in (0, 0.5, 1) for k in (0, 0.5, 1)])
    at = np.concatenate([grid, rng.uniform(0, 1, (21, 3)), np.repeat(rng.uniform(0, 1, (6, 1)), 3, 1)]).round(6)
    cams = [json.loads(line) for line in open("assets/cameras.jsonl")]
    looks = {c["id"]: r(engine.colour(at, c["p"])) for c in cams}
    light = np.array([0, 0.001, 0.01, 0.05, 0.18, 0.5, 1, 2, 8, 40])
    (OUT / "colour.json").write_text(json.dumps({"at": r(at), "looks": looks, "light": r(light), "film": r(engine.film(light))}))

    photos = []
    for name, cam in (("day", "marigold"), ("sea", "neon"), ("night", "postcard")):
        x = small(hdr.read(f"test/scenes/{name}.hdr").astype(float), 60, 45)
        q = (engine.colour(engine.film(x), next(c["p"] for c in cams if c["id"] == cam)) * 255).round().astype(np.uint8)
        (OUT / f"{name}.rgb").write_bytes(q.tobytes())
        photos.append(q / 255)
    made = {name: r(steal.steal(p)(at)) for name, p in zip(("day", "sea", "night"), photos)}
    made["all"] = r(steal.steal(np.concatenate(photos))(at))
    (OUT / "steal.json").write_text(json.dumps({"at": r(at), "looks": made}))
