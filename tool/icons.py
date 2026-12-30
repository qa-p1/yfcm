"""Draws the icons of all systems from assets/icon/icon.svg.   pip install cairosvg pillow ; python3 tool/icons.py"""

import io
import pathlib
import re

import cairosvg
from PIL import Image, ImageDraw

ROOT = pathlib.Path(__file__).resolve().parent.parent
SVG = (ROOT / "assets/icon/icon.svg").read_text()
PLATE = "#F3ECEA"


def draw(svg, size):
    return Image.open(io.BytesIO(cairosvg.svg2png(svg.encode(), output_width=size, output_height=size))).convert("RGBA")


def rounded(img, share, inset=0.0):
    """A plate with round corners, with free space around it as the system wants."""
    n = img.width
    big = Image.new("L", (n * 4, n * 4))
    ImageDraw.Draw(big).rounded_rectangle((0, 0, n * 4 - 1, n * 4 - 1), n * 4 * share, 255)
    img = img.copy()
    img.putalpha(big.resize((n, n), Image.LANCZOS))
    if not inset:
        return img
    out, m = Image.new("RGBA", (n, n)), round(n * inset)
    out.alpha_composite(img.resize((n - 2 * m, n - 2 * m), Image.LANCZOS), (m, m))
    return out


def save(img, path):
    path = ROOT / path
    path.parent.mkdir(parents=True, exist_ok=True)
    img.save(path)


def wide(svg):
    """The drawing without its plate, on a field of 108 where the middle 72 is always seen."""
    return re.sub(r"<rect[^>]*/>", "", svg, count=1).replace('viewBox="0 0 1024 1024"', 'viewBox="-150 -150 1324 1324"')


ONE = """<svg xmlns="http://www.w3.org/2000/svg" viewBox="VIEW" fill="none" stroke="#FFFFFF">
<circle cx="512" cy="512" r="344" stroke-width="56"/><circle cx="512" cy="512" r="228" stroke-width="72"/>
<circle cx="600" cy="424" r="62" fill="#FFFFFF" stroke="none"/></svg>"""


def main():
    for f in (ROOT / "ios/Runner/Assets.xcassets/AppIcon.appiconset").glob("*.png"):
        n = Image.open(f).width
        draw(SVG, n).convert("RGB").save(f)
    for f in (ROOT / "macos/Runner/Assets.xcassets/AppIcon.appiconset").glob("*.png"):
        n = Image.open(f).width
        rounded(draw(SVG, max(n, 256)), 0.225, 0.095).resize((n, n), Image.LANCZOS).save(f)
    ico = rounded(draw(SVG, 256), 0.18)
    ico.save(ROOT / "windows/runner/resources/app_icon.ico", sizes=[(s, s) for s in (16, 24, 32, 48, 64, 128, 256)])
    for n in (64, 128, 256, 512):
        save(rounded(draw(SVG, n), 0.2), f"linux/icons/{n}.png")
    save(rounded(draw(SVG, 512), 0.2), "assets/icon/icon-round.png")
    res = "android/app/src/main/res"
    for name, k in dict(mdpi=1, hdpi=1.5, xhdpi=2, xxhdpi=3, xxxhdpi=4).items():
        save(rounded(draw(SVG, round(48 * k)), 0.22), f"{res}/mipmap-{name}/ic_launcher.png")
        save(draw(wide(SVG), round(108 * k)), f"{res}/mipmap-{name}/ic_launcher_front.png")
        save(draw(ONE.replace("VIEW", "-250 -250 1524 1524"), round(108 * k)), f"{res}/mipmap-{name}/ic_launcher_one.png")
        save(draw(ONE.replace("VIEW", "112 112 800 800"), round(24 * k)), f"{res}/drawable-{name}/ic_note.png")
    (ROOT / res / "mipmap-anydpi-v26").mkdir(exist_ok=True)
    (ROOT / res / "mipmap-anydpi-v26/ic_launcher.xml").write_text(
        '<?xml version="1.0" encoding="utf-8"?>\n'
        '<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android">\n'
        f'    <background><color android:color="{PLATE}"/></background>\n'
        '    <foreground android:drawable="@mipmap/ic_launcher_front"/>\n'
        '    <monochrome android:drawable="@mipmap/ic_launcher_one"/>\n</adaptive-icon>\n'
    )


if __name__ == "__main__":
    main()
