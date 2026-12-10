#!/usr/bin/env python3
"""Fetch a city map extract from OpenStreetMap and write it as game JSON.

The script queries the Overpass API for a square bounding box around a city
centre, keeps drivable roads, buildings and a few named districts, clips the
geometry to the requested box, projects everything to metres with an
equirectangular projection (north is -y) and writes the compact
``CityMapData`` format consumed by the Godot client.

Cities are selected with a positional preset argument, e.g.
``python tools/fetch_osm_city.py london``. Without an argument the ``berlin``
preset is used (the historical behaviour). Explicit ``--center``/``--size``/
``--output``/``--id``/``--name`` flags still override the preset values.

    {"id", "display_name", "bounds": {"x", "y", "w", "h"},
     "roads": [{"class", "name", "points"}],
     "buildings": [[[x, y], ...]],
     "districts": [{"name", "center", "radius"}]}

Only the Python standard library is used, so the tool runs anywhere Python 3
is available. The Overpass response is not cached: run the script again if
the extract needs to be regenerated.
"""

from __future__ import annotations

import argparse
import json
import math
import os
import sys
import time
import urllib.error
import urllib.parse
import urllib.request

OVERPASS_URL = "https://overpass-api.de/api/interpreter"
USER_AGENT = "Random-City-Map-Fetcher/1.0 (Godot game data pipeline)"

# Named city presets, selected with the positional CLI argument. Each preset
# fixes the extract centre, its size, the stored id/display name and the
# district labels projected onto the map.
CITY_PRESETS = {
    "berlin": {
        "id": "berlin-mitte",
        "display_name": "Berlin - Mitte",
        "center": (52.5200, 13.4050),
        "size_m": 2500.0,
        "districts": (
            {"name": "Mitte", "lat": 52.5200, "lon": 13.4050, "radius": 800.0},
            {"name": "Tiergarten", "lat": 52.5140, "lon": 13.3890, "radius": 750.0},
            {"name": "Kreuzberg", "lat": 52.5040, "lon": 13.4100, "radius": 800.0},
        ),
    },
    "london": {
        "id": "london",
        "display_name": "London - Central",
        "center": (51.5074, -0.1278),
        "size_m": 2500.0,
        "districts": (
            {"name": "Westminster", "lat": 51.4995, "lon": -0.1272, "radius": 700.0},
            {"name": "Soho", "lat": 51.5136, "lon": -0.1360, "radius": 450.0},
            {"name": "Covent Garden", "lat": 51.5117, "lon": -0.1240, "radius": 400.0},
            {"name": "South Bank", "lat": 51.5050, "lon": -0.1130, "radius": 550.0},
            {"name": "Victoria", "lat": 51.4965, "lon": -0.1420, "radius": 500.0},
        ),
    },
    "new-york": {
        "id": "new-york",
        "display_name": "New York - Lower Manhattan",
        "center": (40.7128, -74.0060),
        "size_m": 2500.0,
        "districts": (
            {"name": "Tribeca", "lat": 40.7163, "lon": -74.0086, "radius": 450.0},
            {"name": "SoHo", "lat": 40.7233, "lon": -74.0000, "radius": 450.0},
            {"name": "Financial District", "lat": 40.7075, "lon": -74.0080, "radius": 600.0},
            {"name": "Chinatown", "lat": 40.7150, "lon": -73.9970, "radius": 400.0},
            {"name": "Battery Park", "lat": 40.7033, "lon": -74.0170, "radius": 350.0},
        ),
    },
}
DEFAULT_PRESET = "berlin"

DEFAULT_CENTER = CITY_PRESETS[DEFAULT_PRESET]["center"]
DEFAULT_SIZE_M = CITY_PRESETS[DEFAULT_PRESET]["size_m"]
DEFAULT_OUTPUT = os.path.join("data", "city", CITY_PRESETS[DEFAULT_PRESET]["id"] + ".json")
DEFAULT_CITY_ID = CITY_PRESETS[DEFAULT_PRESET]["id"]
DEFAULT_DISPLAY_NAME = CITY_PRESETS[DEFAULT_PRESET]["display_name"]

# Drivable road classes kept in the extract (railway, footway, cycleway...).
ROAD_CLASSES = (
    "motorway",
    "trunk",
    "primary",
    "secondary",
    "tertiary",
    "residential",
    "unclassified",
    "service",
    "living_street",
)
ROAD_CLASS_SET = frozenset(ROAD_CLASSES)

# Keep the JSON comfortably below the ~3 MB budget.
MAX_JSON_BYTES = 2_950_000
MIN_BUILDING_AREA_M2 = 120.0
COORD_DECIMALS = 1

# Berlin districts kept as a module-level alias for backwards compatibility.
# District centres are projected like the OSM data and clamped into the
# extract, so the labels always land on the map.
KNOWN_DISTRICTS = CITY_PRESETS[DEFAULT_PRESET]["districts"]

# Progressively more aggressive building simplification used when the first
# pass does not fit into MAX_JSON_BYTES: (minimum area, RDP tolerance).
SIMPLIFY_SCHEDULE = (
    (MIN_BUILDING_AREA_M2, 1.0),
    (MIN_BUILDING_AREA_M2, 2.0),
    (160.0, 2.5),
    (220.0, 3.0),
    (320.0, 4.0),
    (500.0, 5.0),
)


class EquirectangularProjection:
    """Local metres around a reference point; north maps to negative y."""

    METERS_PER_DEGREE_LAT = 110540.0
    METERS_PER_DEGREE_LON = 111320.0

    def __init__(self, lat0: float, lon0: float) -> None:
        self.lat0 = lat0
        self.lon0 = lon0
        self._m_per_deg_lat = self.METERS_PER_DEGREE_LAT
        self._m_per_deg_lon = math.cos(math.radians(lat0)) * self.METERS_PER_DEGREE_LON

    def project(self, lat: float, lon: float) -> tuple[float, float]:
        x = (lon - self.lon0) * self._m_per_deg_lon
        y = (self.lat0 - lat) * self._m_per_deg_lat
        return x, y

    def bounding_box(self, half_width_m: float, half_height_m: float) -> tuple[float, float, float, float]:
        """Return (south, west, north, east) degrees for a metre-sized box."""
        half_lon = half_width_m / self._m_per_deg_lon
        half_lat = half_height_m / self._m_per_deg_lat
        return (
            self.lat0 - half_lat,
            self.lon0 - half_lon,
            self.lat0 + half_lat,
            self.lon0 + half_lon,
        )


# --------------------------------------------------------------------------
# Overpass
# --------------------------------------------------------------------------


def build_overpass_query(bounds: tuple[float, float, float, float]) -> str:
    south, west, north, east = bounds
    bbox = f"{south:.6f},{west:.6f},{north:.6f},{east:.6f}"
    highway = "|".join(ROAD_CLASSES)
    return (
        "[out:json][timeout:180];\n"
        "(\n"
        f'  way["highway"~"^({highway})$"]({bbox});\n'
        f'  way["building"]({bbox});\n'
        ");\n"
        "out body geom;\n"
    )


def fetch_overpass(query: str, endpoint: str = OVERPASS_URL, retries: int = 4, timeout: int = 180) -> dict:
    """POST an Overpass query and return the decoded JSON, retrying transient errors."""
    body = urllib.parse.urlencode({"data": query}).encode("utf-8")
    headers = {"User-Agent": USER_AGENT, "Accept": "application/json"}
    delay = 5.0
    last_error: Exception | None = None
    for attempt in range(1, retries + 1):
        try:
            request = urllib.request.Request(endpoint, data=body, headers=headers)
            with urllib.request.urlopen(request, timeout=timeout) as response:
                raw = response.read()
            payload = json.loads(raw)
            remark = payload.get("remark")
            if remark and not payload.get("elements"):
                raise OSError(f"Overpass error: {remark}")
            return payload
        except (urllib.error.URLError, TimeoutError, OSError, json.JSONDecodeError) as exc:
            last_error = exc
            if attempt >= retries:
                break
            print(f"Overpass request failed (attempt {attempt}/{retries}): {exc}", file=sys.stderr)
            time.sleep(delay)
            delay *= 2.0
    raise RuntimeError(f"Overpass request failed after {retries} attempts: {last_error}")


# --------------------------------------------------------------------------
# Geometry helpers
# --------------------------------------------------------------------------


def round_coord(value: float) -> float:
    rounded = round(value, COORD_DECIMALS)
    return 0.0 if rounded == 0.0 else rounded


def round_point(point: tuple[float, float]) -> tuple[float, float]:
    return round_coord(point[0]), round_coord(point[1])


def dedupe_points(points: list[tuple[float, float]]) -> list[tuple[float, float]]:
    """Drop consecutive duplicate points (also merges points after rounding)."""
    out: list[tuple[float, float]] = []
    for point in points:
        if not out or out[-1] != point:
            out.append(point)
    return out


def polygon_area(ring: list[tuple[float, float]]) -> float:
    """Absolute shoelace area in square metres."""
    total = 0.0
    count = len(ring)
    for index in range(count):
        x1, y1 = ring[index]
        x2, y2 = ring[(index + 1) % count]
        total += x1 * y2 - x2 * y1
    return abs(total) * 0.5


def _distance_sq(a: tuple[float, float], b: tuple[float, float]) -> float:
    dx = a[0] - b[0]
    dy = a[1] - b[1]
    return dx * dx + dy * dy


def _rdp(points: list[tuple[float, float]], tolerance: float) -> list[tuple[float, float]]:
    """Iterative Ramer-Douglas-Peucker simplification of an open polyline."""
    if len(points) < 3:
        return list(points)
    keep = [False] * len(points)
    keep[0] = True
    keep[-1] = True
    tolerance_sq = tolerance * tolerance
    stack: list[tuple[int, int]] = [(0, len(points) - 1)]
    while stack:
        start, end = stack.pop()
        if end <= start + 1:
            continue
        ax, ay = points[start]
        bx, by = points[end]
        dx = bx - ax
        dy = by - ay
        denom = dx * dx + dy * dy
        worst_sq = -1.0
        worst_index = -1
        for index in range(start + 1, end):
            px, py = points[index]
            if denom <= 1e-12:
                dist_sq = (px - ax) * (px - ax) + (py - ay) * (py - ay)
            else:
                t = ((px - ax) * dx + (py - ay) * dy) / denom
                t = max(0.0, min(1.0, t))
                ex = ax + t * dx
                ey = ay + t * dy
                dist_sq = (px - ex) * (px - ex) + (py - ey) * (py - ey)
            if dist_sq > worst_sq:
                worst_sq = dist_sq
                worst_index = index
        if worst_sq > tolerance_sq and worst_index > start:
            keep[worst_index] = True
            stack.append((start, worst_index))
            stack.append((worst_index, end))
    return [point for point, kept in zip(points, keep) if kept]


def simplify_ring(ring: list[tuple[float, float]], tolerance: float) -> list[tuple[float, float]]:
    """Simplify a closed ring by splitting it into two arcs that share anchors."""
    if len(ring) <= 4:
        return list(ring)
    anchor = ring[0]
    far_index = max(range(1, len(ring)), key=lambda index: _distance_sq(anchor, ring[index]))
    first = _rdp(ring[: far_index + 1], tolerance)
    second = _rdp(ring[far_index:] + [anchor], tolerance)
    simplified = first[:-1] + second[:-1]
    return simplified if len(simplified) >= 3 else []


def _clip_segment(
    start: tuple[float, float],
    end: tuple[float, float],
    rect_min: tuple[float, float],
    rect_max: tuple[float, float],
) -> tuple[tuple[float, float], tuple[float, float]] | None:
    """Liang-Barsky clip of one segment against an axis-aligned rectangle."""
    x0, y0 = start
    x1, y1 = end
    dx = x1 - x0
    dy = y1 - y0
    t0, t1 = 0.0, 1.0
    for p, q in (
        (-dx, x0 - rect_min[0]),
        (dx, rect_max[0] - x0),
        (-dy, y0 - rect_min[1]),
        (dy, rect_max[1] - y0),
    ):
        if abs(p) < 1e-12:
            if q < 0.0:
                return None
            continue
        ratio = q / p
        if p < 0.0:
            if ratio > t1:
                return None
            t0 = max(t0, ratio)
        else:
            if ratio < t0:
                return None
            t1 = min(t1, ratio)
    if t0 > t1:
        return None
    return (x0 + t0 * dx, y0 + t0 * dy), (x0 + t1 * dx, y0 + t1 * dy)


def _clip_polyline(
    points: list[tuple[float, float]],
    rect_min: tuple[float, float],
    rect_max: tuple[float, float],
) -> list[list[tuple[float, float]]]:
    """Clip a polyline, returning the chains that remain inside the rectangle."""
    chains: list[list[tuple[float, float]]] = []
    chain: list[tuple[float, float]] = []
    for index in range(len(points) - 1):
        clipped = _clip_segment(points[index], points[index + 1], rect_min, rect_max)
        if clipped is None:
            if len(chain) >= 2:
                chains.append(chain)
            chain = []
            continue
        start, end = clipped
        if _distance_sq(start, end) <= 1e-12:
            continue
        if chain and _distance_sq(chain[-1], start) > 1e-4:
            if len(chain) >= 2:
                chains.append(chain)
            chain = []
        if not chain:
            chain = [start]
        chain.append(end)
    if len(chain) >= 2:
        chains.append(chain)
    return chains


def _clip_ring_axis(
    points: list[tuple[float, float]],
    axis: int,
    limit: float,
    keep_greater: bool,
) -> list[tuple[float, float]]:
    if not points:
        return []
    result: list[tuple[float, float]] = []
    previous = points[-1]
    previous_inside = previous[axis] >= limit if keep_greater else previous[axis] <= limit
    for current in points:
        current_inside = current[axis] >= limit if keep_greater else current[axis] <= limit
        if current_inside != previous_inside:
            denominator = current[axis] - previous[axis]
            if abs(denominator) > 1e-12:
                t = (limit - previous[axis]) / denominator
                result.append((
                    previous[0] + t * (current[0] - previous[0]),
                    previous[1] + t * (current[1] - previous[1]),
                ))
        if current_inside:
            result.append(current)
        previous = current
        previous_inside = current_inside
    return result


def _clip_ring(
    ring: list[tuple[float, float]],
    rect_min: tuple[float, float],
    rect_max: tuple[float, float],
) -> list[tuple[float, float]]:
    """Sutherland-Hodgman clip of a polygon against an axis-aligned rectangle."""
    points = _clip_ring_axis(ring, 0, rect_min[0], True)
    points = _clip_ring_axis(points, 0, rect_max[0], False)
    points = _clip_ring_axis(points, 1, rect_min[1], True)
    points = _clip_ring_axis(points, 1, rect_max[1], False)
    return points


def clip_roads(
    roads: list[dict],
    rect_min: tuple[float, float],
    rect_max: tuple[float, float],
) -> list[dict]:
    """Cut roads to the extract rectangle; one way can yield several pieces."""
    result: list[dict] = []
    for road in roads:
        for segment in _clip_polyline(road["points"], rect_min, rect_max):
            if len(segment) >= 2:
                result.append({"class": road["class"], "name": road["name"], "points": segment})
    return result


def clip_buildings(
    buildings: list[dict],
    rect_min: tuple[float, float],
    rect_max: tuple[float, float],
) -> list[dict]:
    """Cut buildings to the extract rectangle and drop degenerate slivers."""
    result: list[dict] = []
    for building in buildings:
        ring = dedupe_points(_clip_ring(building["ring"], rect_min, rect_max))
        if len(ring) >= 2 and ring[0] == ring[-1]:
            ring.pop()
        if len(ring) < 3:
            continue
        area = polygon_area(ring)
        if area < 40.0:
            continue
        result.append({"ring": ring, "area": area})
    return result


# --------------------------------------------------------------------------
# Extract building
# --------------------------------------------------------------------------


def parse_elements(payload: dict, projection: EquirectangularProjection) -> tuple[list[dict], list[dict]]:
    """Split the Overpass response into projected roads and building rings."""
    roads: list[dict] = []
    buildings: list[dict] = []
    for element in payload.get("elements", []):
        if element.get("type") != "way":
            continue
        geometry = element.get("geometry")
        if not geometry:
            continue
        tags = element.get("tags") or {}
        points: list[tuple[float, float]] = []
        for node in geometry:
            if not node:
                continue
            points.append(projection.project(float(node["lat"]), float(node["lon"])))
        if len(points) < 2:
            continue
        highway = tags.get("highway")
        if highway in ROAD_CLASS_SET:
            roads.append({
                "class": highway,
                "name": str(tags.get("name") or "").strip(),
                "points": points,
            })
            continue
        building = tags.get("building")
        if building in (None, "", "no"):
            continue
        ring = dedupe_points(points)
        if len(ring) >= 2 and ring[0] == ring[-1]:
            ring.pop()
        if len(ring) < 3:
            continue
        area = polygon_area(ring)
        if area >= MIN_BUILDING_AREA_M2:
            buildings.append({"ring": ring, "area": area})
    return roads, buildings


def shift_to_origin(roads: list[dict], buildings: list[dict]) -> tuple[float, float, float, float]:
    """Translate all geometry so the minimum corner is (0, 0).

    Returns ``(offset_x, offset_y, width, height)`` where the offset is the
    translation that was subtracted and the size is the geometry extent.
    """
    min_x = min_y = math.inf
    max_x = max_y = -math.inf
    for road in roads:
        for x, y in road["points"]:
            min_x = min(min_x, x)
            max_x = max(max_x, x)
            min_y = min(min_y, y)
            max_y = max(max_y, y)
    for building in buildings:
        for x, y in building["ring"]:
            min_x = min(min_x, x)
            max_x = max(max_x, x)
            min_y = min(min_y, y)
            max_y = max(max_y, y)
    if not math.isfinite(min_x):
        raise RuntimeError("Overpass returned no usable geometry")
    for road in roads:
        road["points"] = [(x - min_x, y - min_y) for x, y in road["points"]]
    for building in buildings:
        building["ring"] = [(x - min_x, y - min_y) for x, y in building["ring"]]
    return min_x, min_y, max_x - min_x, max_y - min_y


def clean_roads(roads: list[dict]) -> list[dict]:
    """Round to decimetres, merge consecutive points and join split named ways."""
    cleaned: list[dict] = []
    for road in roads:
        points = dedupe_points([round_point(point) for point in road["points"]])
        if len(points) < 2:
            continue
        cleaned.append({"class": road["class"], "name": road["name"], "points": points})
    return _merge_named_roads(cleaned)


def _merge_named_roads(roads: list[dict]) -> list[dict]:
    groups: dict[tuple[str, str], list[list[tuple[float, float]]]] = {}
    result: list[dict] = []
    for road in roads:
        if not road["name"]:
            result.append(road)
            continue
        groups.setdefault((road["class"], road["name"]), []).append(road["points"])
    for (road_class, name), chains in groups.items():
        for points in _chain_ways(chains):
            result.append({"class": road_class, "name": name, "points": points})
    return result


def _chain_ways(ways: list[list[tuple[float, float]]]) -> list[list[tuple[float, float]]]:
    """Greedily join polylines that share end points."""
    remaining = [list(way) for way in ways]
    chains: list[list[tuple[float, float]]] = []
    while remaining:
        chain = remaining.pop(0)
        extended = True
        while extended and remaining:
            extended = False
            for index, way in enumerate(remaining):
                if way[0] == chain[-1]:
                    chain.extend(way[1:])
                elif way[-1] == chain[-1]:
                    chain.extend(reversed(way[:-1]))
                elif way[-1] == chain[0]:
                    chain = way[:-1] + chain
                elif way[0] == chain[0]:
                    chain = list(reversed(way[1:])) + chain
                else:
                    continue
                remaining.pop(index)
                extended = True
                break
        chains.append(chain)
    return chains


def build_buildings(raw_buildings: list[dict], min_area: float, tolerance: float) -> list[list[list[float]]]:
    """Simplify, round and serialise building rings that keep enough area."""
    entries: list[tuple[float, list[list[float]]]] = []
    for building in raw_buildings:
        ring = building["ring"]
        if building["area"] < min_area:
            continue
        simplified = simplify_ring(ring, tolerance)
        if len(simplified) < 3:
            continue
        rounded = dedupe_points([round_point(point) for point in simplified])
        if len(rounded) >= 2 and rounded[0] == rounded[-1]:
            rounded.pop()
        if len(rounded) < 3:
            continue
        area = polygon_area(rounded)
        if area < 20.0:
            continue
        entries.append((area, [[point[0], point[1]] for point in rounded]))
    # Largest buildings first keeps the important shapes when the budget trims.
    entries.sort(key=lambda entry: entry[0], reverse=True)
    return [entry[1] for entry in entries]


def serialise_roads(roads: list[dict]) -> list[dict]:
    return [
        {
            "class": road["class"],
            "name": road["name"],
            "points": [[point[0], point[1]] for point in road["points"]],
        }
        for road in roads
    ]


def build_districts(
    projection: EquirectangularProjection,
    offset: tuple[float, float],
    width: float,
    height: float,
    districts: tuple[dict, ...] = KNOWN_DISTRICTS,
) -> list[dict]:
    result: list[dict] = []
    margin = min(100.0, width * 0.25, height * 0.25)
    for district in districts:
        x, y = projection.project(district["lat"], district["lon"])
        x -= offset[0]
        y -= offset[1]
        center_x = min(max(x, margin), width - margin)
        center_y = min(max(y, margin), height - margin)
        result.append({
            "name": district["name"],
            "center": [round_coord(center_x), round_coord(center_y)],
            "radius": round_coord(district["radius"]),
        })
    return result


def make_payload(
    city_id: str,
    display_name: str,
    width: float,
    height: float,
    roads: list[dict],
    buildings: list[list[list[float]]],
    districts: list[dict],
) -> dict:
    return {
        "id": city_id,
        "display_name": display_name,
        "bounds": {
            "x": 0.0,
            "y": 0.0,
            "w": round_coord(width),
            "h": round_coord(height),
        },
        "roads": roads,
        "buildings": buildings,
        "districts": districts,
    }


def encoded_size(payload: dict) -> int:
    return len(json.dumps(payload, ensure_ascii=False, separators=(",", ":")).encode("utf-8"))


def fit_payload(payload: dict, buildings: list[list[list[float]]], max_bytes: int) -> dict:
    """Shrink the building set until the encoded payload fits the byte budget."""
    if encoded_size(payload) <= max_bytes:
        return payload
    low, high = 0, len(buildings)
    best = 0
    while low <= high:
        middle = (low + high) // 2
        payload["buildings"] = buildings[:middle]
        if encoded_size(payload) <= max_bytes:
            best = middle
            low = middle + 1
        else:
            high = middle - 1
    payload["buildings"] = buildings[:best]
    return payload


def build_city(
    center: tuple[float, float],
    size_m: float,
    output: str,
    endpoint: str,
    city_id: str,
    display_name: str,
    districts: tuple[dict, ...] = KNOWN_DISTRICTS,
) -> dict:
    projection = EquirectangularProjection(center[0], center[1])
    bounds = projection.bounding_box(size_m * 0.5, size_m * 0.5)
    query = build_overpass_query(bounds)
    print(
        "Querying Overpass: centre %.4f,%.4f  %.0f m  (%.5f,%.5f,%.5f,%.5f)"
        % (center[0], center[1], size_m, *bounds),
        file=sys.stderr,
    )
    payload = fetch_overpass(query, endpoint)

    roads, buildings = parse_elements(payload, projection)
    # Overpass returns complete ways for anything touching the box, so cut the
    # geometry back to the requested square before measuring the world bounds.
    half = size_m * 0.5
    rect_min = (-half, -half)
    rect_max = (half, half)
    roads = clip_roads(roads, rect_min, rect_max)
    buildings = clip_buildings(buildings, rect_min, rect_max)
    if not roads:
        raise RuntimeError("Overpass returned no drivable roads for this area")
    print(
        f"Parsed {len(roads)} road pieces and {len(buildings)} buildings inside the box",
        file=sys.stderr,
    )

    offset_x, offset_y, width, height = shift_to_origin(roads, buildings)
    roads = clean_roads(roads)
    district_labels = build_districts(projection, (offset_x, offset_y), width, height, districts)

    serialised_roads = serialise_roads(roads)
    final_payload = make_payload(city_id, display_name, width, height, serialised_roads, [], district_labels)
    for min_area, tolerance in SIMPLIFY_SCHEDULE:
        final_payload["buildings"] = build_buildings(buildings, min_area, tolerance)
        if encoded_size(final_payload) <= MAX_JSON_BYTES:
            break
    final_payload = fit_payload(final_payload, final_payload["buildings"], MAX_JSON_BYTES)
    if encoded_size(final_payload) > MAX_JSON_BYTES:
        raise RuntimeError("Extract still exceeds the size budget after trimming buildings")

    directory = os.path.dirname(output)
    if directory:
        os.makedirs(directory, exist_ok=True)
    with open(output, "w", encoding="utf-8") as handle:
        json.dump(final_payload, handle, ensure_ascii=False, separators=(",", ":"))
        handle.write("\n")
    print(
        "Wrote %s: %.0f x %.0f m, %d roads, %d buildings, %d districts, %.2f MB"
        % (
            output,
            width,
            height,
            len(serialised_roads),
            len(final_payload["buildings"]),
            len(district_labels),
            os.path.getsize(output) / (1024.0 * 1024.0),
        ),
        file=sys.stderr,
    )
    return final_payload


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument(
        "city",
        nargs="?",
        default=DEFAULT_PRESET,
        choices=sorted(CITY_PRESETS),
        help="city preset to fetch (default: %(default)s); presets: " + ", ".join(sorted(CITY_PRESETS)),
    )
    parser.add_argument("--center", default=None, help="lat,lon of the extract centre (overrides the preset)")
    parser.add_argument("--size", type=float, default=None, help="square extract size in metres (overrides the preset)")
    parser.add_argument("--output", default=None, help="output JSON path (default: data/city/<preset id>.json)")
    parser.add_argument("--endpoint", default=OVERPASS_URL, help="Overpass interpreter URL")
    parser.add_argument("--id", default=None, help="city id stored in the JSON (overrides the preset)")
    parser.add_argument("--name", default=None, help="display name stored in the JSON (overrides the preset)")
    args = parser.parse_args(argv)

    preset = CITY_PRESETS[args.city]
    center = preset["center"]
    if args.center is not None:
        try:
            lat_text, lon_text = args.center.split(",", 1)
            center = (float(lat_text), float(lon_text))
        except ValueError:
            parser.error("--center must look like 52.5200,13.4050")
    size = preset["size_m"] if args.size is None else args.size
    if size <= 0.0:
        parser.error("--size must be positive")
    output = args.output or os.path.join("data", "city", preset["id"] + ".json")
    city_id = args.id or preset["id"]
    display_name = args.name or preset["display_name"]

    build_city(center, size, output, args.endpoint, city_id, display_name, preset["districts"])
    return 0


if __name__ == "__main__":
    sys.exit(main())
