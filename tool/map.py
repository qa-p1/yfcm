#!/usr/bin/env python3
"""Makes `assets/world.map`, the small map of the roll, out of files of Natural Earth (public domain).

    python tool/map.py FOLDER_WITH_GEOJSON assets/world.map

It wants ne_110m_land, ne_50m_land, ne_50m_lakes, ne_50m_admin_0_boundary_lines_land, ne_50m_rivers_lake_centerlines,
ne_10m_admin_1_states_provinces_lines and ne_10m_populated_places_simple, as they are in the folder `geojson` of
https://github.com/nvkelso/natural-earth-vector.

The file: `YFM1`, then layers, then places. All numbers are varints, signed ones in zigzag. A place on the earth is two whole
numbers in steps of 1/180 degree, and each point of a line is written as the way from the one before.

    layers: count, and for each: kind, number of lines, and for each line: number of points, points
    places: number of countries, their names, number of places, and for each: name, country, size, east, north
"""
import json
import pathlib
import sys

STEP = 180
KINDS = {'far': 0, 'land': 1, 'lake': 2, 'river': 3, 'border': 4, 'open border': 5, 'state': 6}


def varint(n):
    out = bytearray()
    while n > 127:
        out.append(n & 127 | 128)
        n >>= 7
    out.append(n)
    return bytes(out)


def signed(n):
    return varint(n << 1 if n >= 0 else (-n << 1) - 1)


def word(s):
    b = s.encode()
    return varint(len(b)) + b


def thin(p, much):
    """Douglas and Peucker, without recursion: leaves out points that lie nearer than `much` to the line."""
    keep = [False] * len(p)
    keep[0] = keep[-1] = True
    todo = [(0, len(p) - 1)]
    while todo:
        a, b = todo.pop()
        (ax, ay), (bx, by) = p[a], p[b]
        dx, dy = bx - ax, by - ay
        far, at = much * much, -1
        for i in range(a + 1, b):
            x, y = p[i][0] - ax, p[i][1] - ay
            t = max(0, min(1, (x * dx + y * dy) / (dx * dx + dy * dy))) if dx or dy else 0
            d = (x - t * dx) ** 2 + (y - t * dy) ** 2
            if d > far:
                far, at = d, i
        if at >= 0:
            keep[at] = True
            todo += [(a, at), (at, b)]
    return [q for q, k in zip(p, keep) if k]


def lines(g):
    kind, c = g['type'], g['coordinates']
    if kind == 'LineString':
        return [c]
    if kind in ('MultiLineString', 'Polygon'):
        return c
    if kind == 'MultiPolygon':
        return [r for p in c for r in p]
    raise ValueError(kind)


def main():
    folder, to = pathlib.Path(sys.argv[1]), pathlib.Path(sys.argv[2])

    def read(name):
        for f in json.loads((folder / f'{name}.geojson').read_text())['features']:
            if f['geometry']:
                yield {k.lower(): v for k, v in f['properties'].items()}, f['geometry']

    layers = {k: [] for k in KINDS}
    for _, g in read('ne_110m_land'):
        layers['far'] += lines(g)
    for _, g in read('ne_50m_land'):
        layers['land'] += lines(g)
    for p, g in read('ne_50m_lakes'):
        if (p.get('scalerank') or 0) <= 3:
            layers['lake'] += lines(g)[:1]
    for p, g in read('ne_50m_rivers_lake_centerlines'):
        layers['river'] += lines(g)
    for p, g in read('ne_50m_admin_0_boundary_lines_land'):
        # Where people do not agree on a border, the map says so with dots.
        agreed = 'international boundary' in (p.get('featurecla') or '').lower()
        layers['border' if agreed else 'open border'] += lines(g)
    for p, g in read('ne_10m_admin_1_states_provinces_lines'):
        if (p.get('scalerank') or 9) <= 4:
            layers['state'] += lines(g)

    out = bytearray(b'YFM1') + varint(len(layers))
    for kind, all_ in layers.items():
        much = {'far': 0.05, 'state': 0.03, 'river': 0.02}.get(kind, 0.008)
        done = []
        for l in all_:
            q = []
            for e, n, *_ in thin(l, much):
                at = (round(e * STEP), round(n * STEP))
                if not q or q[-1] != at:
                    q.append(at)
            if len(q) > 1:
                done.append(q)
        out += varint(KINDS[kind]) + varint(len(done))
        size = len(out)
        for q in done:
            out += varint(len(q))
            x = y = 0
            for e, n in q:
                out += signed(e - x) + signed(n - y)
                x, y = e, n
        print(f'{kind}: {len(done)} lines, {sum(map(len, done))} points, {len(out) - size} bytes')

    places = []
    for p, g in read('ne_10m_populated_places_simple'):
        e, n = g['coordinates'][:2]
        # 0 is a village, 9 the largest cities.
        people = max(p.get('pop_max') or 0, 0)
        size = sum(people >= s for s in (1e4, 5e4, 1e5, 2.5e5, 5e5, 1e6, 2.5e6, 5e6, 1e7))
        places.append((-size, p['name'], p['adm0name'], round(e * STEP), round(n * STEP)))
    places.sort()
    countries = sorted({p[2] for p in places})
    size = len(out)
    out += varint(len(countries)) + b''.join(word(c) for c in countries) + varint(len(places))
    for s, name, country, e, n in places:
        out += word(name) + varint(countries.index(country)) + varint(-s) + signed(e) + signed(n)
    print(f'places: {len(places)} in {len(countries)} countries, {len(out) - size} bytes')
    to.write_bytes(out)
    print(f'{to}: {len(out)} bytes')


main()
