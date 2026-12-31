#!/usr/bin/env python3
"""Collects the licence texts of all Rust crates, fonts and Android libraries in yfcm into assets/licences.json.

Flutter does the same for Dart packages by itself. Run it after a change of rust/Cargo.lock or of a font:

    python3 tool/licences.py

Every text is there once, with the names of all that use it. Needs `cargo` and the sources that it has fetched.
"""
import json
import pathlib
import re
import subprocess

root = pathlib.Path(__file__).resolve().parent.parent
meta = json.loads(
    subprocess.run(
        ["cargo", "metadata", "--format-version", "1", "--locked", "--manifest-path", root / "rust/Cargo.toml"],
        check=True, capture_output=True, text=True,
    ).stdout
)

# Only what goes into the app: no tools for building or testing.
nodes = {n["id"]: n for n in meta["resolve"]["nodes"]}
todo, used = list(meta["workspace_members"]), set()
while todo:
    n = nodes[todo.pop()]
    if n["id"] in used:
        continue
    used.add(n["id"])
    todo += [d["pkg"] for d in n["deps"] if any(k["kind"] is None for k in d["dep_kinds"])]

texts = {}


def add(name, text):
    text = text.replace("\r\n", "\n").strip()
    # The same licence with other spaces and line ends is the same text.
    key = re.sub(r"\s+", " ", text)
    texts.setdefault(key, [text, set()])[1].add(name)


apache = None
missing = []
for p in meta["packages"]:
    if p["id"] not in used or p["source"] is None:
        continue
    folder = pathlib.Path(p["manifest_path"]).parent
    found = [f for f in sorted(folder.iterdir()) if f.is_file() and re.match(r"(LICEN[CS]E|COPYING|COPYRIGHT|NOTICE|UNLICENSE)", f.name, re.I)]
    # One of the licences is enough, and the short one is easier to read. BSD and others stay whole.
    said = p.get("license") or ""
    if " OR " in said and "MIT" in said:
        mit = [f for f in found if "MIT" in f.name.upper()]
        found = mit or found
    for f in found:
        t = f.read_text(errors="replace")
        if "Apache License" in t[:200] and "limitations under the License" in t and apache is None:
            apache = t
        add(p["name"], t)
    if not found:
        missing.append((p["name"], said, ", ".join(p.get("authors") or [])))

mit = """MIT License

Permission is hereby granted, free of charge, to any person obtaining a copy of this software and associated documentation files (the "Software"), to deal in the Software without restriction, including without limitation the rights to use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of the Software, and to permit persons to whom the Software is furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE."""
for name, said, who in missing:
    if "MIT" in said:
        add(name, f"Copyright (c) {who or 'the authors of ' + name}\n\n{mit}")
    elif "Apache-2.0" in said and apache:
        add(name, apache)
    else:
        raise SystemExit(f"{name} has no text for {said}")

for f in sorted((root / "rust/engine/fonts").glob("*.txt")) + sorted((root / "packages/yf_kit/fonts").glob("*.txt")):
    add({"OFL": "Bricolage Grotesque", "Phosphor-MIT": "Phosphor icons"}.get(f.stem, f.stem.replace("-OFL", "").replace("OFL-", "")), f.read_text())
add("CameraX, AndroidX", apache)
add("cargokit", (root / "native/cargokit/LICENSE").read_text())

out = sorted(({"names": sorted(n, key=str.lower), "text": t} for t, n in texts.values()), key=lambda e: e["names"][0].lower())
to = root / "assets/licences.json"
to.write_text(json.dumps(out, ensure_ascii=False, separators=(",", ":")) + "\n")
print(f"{len(used)} crates, {len(out)} texts, {to.stat().st_size // 1024} kB, {len(missing)} without a file of their own")
