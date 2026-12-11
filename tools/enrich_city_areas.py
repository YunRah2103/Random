#!/usr/bin/env python3
"""Add the optional cartography layers (water, parks, rivers) to a city extract.

Re-queries OpenStreetMap for area features only and merges them into an
existing ``data/city/<id>.json`` without touching the roads, buildings or
districts, so a checked-in extract can gain water/parks without a full
regeneration.

    python3 tools/enrich_city_areas.py berlin-mitte
    python3 tools/enrich_city_areas.py london --endpoint https://...

The output keeps the ``CityMapData`` format:

    {"areas": [{"kind", "name", "points"}],
     "rivers": [{"name", "width", "points"}]}

Only way geometry is used (multipolygon relations are too expensive for the
free Overpass endpoints); river centrelines are widened at draw time with an
approximate channel width. Requires network access, like the main OSM tool.
"""

from __future__ import annotations

import argparse
import json
import os
import sys

from fetch_osm_city import (
    CITY_PRESETS,
    OVERPASS_URL,
    EquirectangularProjection,
    _clip_polyline,
    _clip_ring,
    _rdp,
    dedupe_points,
    fetch_overpass,
    polygon_area,
    round_point,
    simplify_ring,
)

# Area kinds kept per tag. Values are the stored `kind`, which MapRenderer and
# MapMeshBaker map to a style.
AREA_KINDS = {
    ("natural", "water"): "water",
    ("leisure", "park"): "park",
    ("leisure", "garden"): "garden",
    ("landuse", "grass"): "grass",
    ("landuse", "forest"): "forest",
    ("landuse", "meadow"): "meadow",
    ("natural", "wood"): "forest",
}

# Minimum polygon area per kind: tiny slivers add bytes without being visible.
MIN_AREA = {"water": 250.0, "park": 600.0, "garden": 400.0, "grass": 1200.0, "forest": 1000.0, "meadow": 1000.0}
RING_TOLERANCE = 2.0
RIVER_TOLERANCE = 3.0

# Approximate channel width in metres for river/canal centrelines. The `width`
# tag wins when present; these keep well-known rivers recognisable.
RIVER_WIDTH_HINTS = {"River Thames": 210.0, "Spree": 52.0, "Spreekanal": 26.0}
DEFAULT_RIVER_WIDTH = 42.0
DEFAULT_CANAL_WIDTH = 20.0


def build_query(bbox: tuple[float, float, float, float]) -> str:
    south, west, north, east = bbox
    box = f"{south:.6f},{west:.6f},{north:.6f},{east:.6f}"
    lines = []
    for (key, value), _kind in AREA_KINDS.items():
        lines.append(f'  way["{key}"="{value}"]({box});')
    lines.append(f'  way["waterway"="river"]({box});')
    lines.append(f'  way["waterway"="canal"]({box});')
    return "[out:json][timeout:180];\n(\n" + "\n".join(lines) + "\n);\nout tags geom;\n"


def parse_width(tags: dict) -> float | None:
    raw = tags.get("width")
    if not raw:
        return None
    try:
        return float(str(raw).split()[0])
    except (ValueError, IndexError):
        return None


def river_width(tags: dict, waterway: str) -> float:
    explicit = parse_width(tags)
    if explicit is not None and explicit > 0.0:
        return explicit
    name = str(tags.get("name") or "")
    if name in RIVER_WIDTH_HINTS:
        return RIVER_WIDTH_HINTS[name]
    return DEFAULT_CANAL_WIDTH if waterway == "canal" else DEFAULT_RIVER_WIDTH


def project_points(geometry: list, projection: EquirectangularProjection) -> list[tuple[float, float]]:
    points = []
    for node in geometry or []:
        if not node:
            continue
        points.append(projection.project(float(node["lat"]), float(node["lon"])))
    return points


def shift(points: list[tuple[float, float]], offset: tuple[float, float]) -> list[tuple[float, float]]:
    return [(x - offset[0], y - offset[1]) for x, y in points]


def parse_areas(
    payload: dict,
    projection: EquirectangularProjection,
    offset: tuple[float, float],
    rect_min: tuple[float, float],
    rect_max: tuple[float, float],
) -> tuple[list[dict], list[dict]]:
    areas: list[dict] = []
    rivers: list[dict] = []
    for element in payload.get("elements", []):
        if element.get("type") != "way":
            continue
        tags = element.get("tags") or {}
        points = project_points(element.get("geometry"), projection)
        if len(points) < 2:
            continue
        waterway = tags.get("waterway")
        if waterway in ("river", "canal"):
            for chain in _clip_polyline(points, rect_min, rect_max):
                simplified = _rdp(chain, RIVER_TOLERANCE)
                shifted = [round_point(point) for point in shift(simplified, offset)]
                shifted = dedupe_points(shifted)
                if len(shifted) >= 2:
                    rivers.append({
                        "name": str(tags.get("name") or "").strip(),
                        "width": round(river_width(tags, waterway), 1),
                        "points": [[x, y] for x, y in shifted],
                    })
            continue
        kind = None
        for (key, value), mapped in AREA_KINDS.items():
            if tags.get(key) == value:
                kind = mapped
                break
        if kind is None:
            continue
        ring = dedupe_points(points)
        if len(ring) >= 2 and ring[0] == ring[-1]:
            ring.pop()
        clipped = dedupe_points(_clip_ring(ring, rect_min, rect_max))
        if len(clipped) >= 2 and clipped[0] == clipped[-1]:
            clipped.pop()
        if len(clipped) < 3:
            continue
        simplified = simplify_ring(clipped, RING_TOLERANCE)
        if len(simplified) < 3:
            continue
        shifted = dedupe_points([round_point(point) for point in shift(simplified, offset)])
        if len(shifted) < 3 or polygon_area(shifted) < MIN_AREA.get(kind, 500.0):
            continue
        areas.append({
            "kind": kind,
            "name": str(tags.get("name") or "").strip(),
            "points": [[x, y] for x, y in shifted],
        })
    return areas, rivers


def enrich(path: str, endpoint: str, dry_run: bool = False) -> dict:
    with open(path, encoding="utf-8") as handle:
        payload = json.load(handle)
    city_id = payload.get("id") or os.path.splitext(os.path.basename(path))[0]
    preset = None
    for entry in CITY_PRESETS.values():
        if entry["id"] == city_id:
            preset = entry
            break
    if preset is None:
        raise SystemExit(f"no city preset known for id '{city_id}'")
    bounds = payload.get("bounds", {})
    width = float(bounds.get("w", preset["size_m"]))
    height = float(bounds.get("h", preset["size_m"]))
    projection = EquirectangularProjection(preset["center"][0], preset["center"][1])
    bbox = projection.bounding_box(width * 0.5, height * 0.5)
    query = build_query(bbox)
    print(f"Querying areas for {city_id} ...", file=sys.stderr)
    fetched = fetch_overpass(query, endpoint)
    half = (width * 0.5, height * 0.5)
    areas, rivers = parse_areas(fetched, projection, (-half[0], -half[1]), (-half[0], -half[1]), half)
    payload["areas"] = areas
    payload["rivers"] = rivers
    if not dry_run:
        with open(path, "w", encoding="utf-8") as handle:
            json.dump(payload, handle, ensure_ascii=False, separators=(",", ":"))
            handle.write("\n")
    print(
        f"{city_id}: {len(areas)} areas, {len(rivers)} river pieces, "
        f"{os.path.getsize(path) / 1024.0:.0f} KB{' (dry run)' if dry_run else ''}",
        file=sys.stderr,
    )
    return payload


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("cities", nargs="+", help="city ids or JSON paths (berlin-mitte, london)")
    parser.add_argument("--endpoint", default=OVERPASS_URL)
    parser.add_argument("--dry-run", action="store_true")
    args = parser.parse_args(argv)
    for city in args.cities:
        path = city
        if not path.endswith(".json"):
            path = os.path.join("data", "city", f"{city}.json")
        enrich(path, args.endpoint, args.dry_run)
    return 0


if __name__ == "__main__":
    sys.exit(main())
