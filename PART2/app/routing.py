from __future__ import annotations

import json
import math
import urllib.error
import urllib.parse
import urllib.request
from typing import Any

from .monuments import PARIS_MONUMENTS, find_monuments_along_route, haversine_km

PARIS_BOUNDS = {
    "min_lat": 48.78,
    "max_lat": 48.94,
    "min_lng": 2.20,
    "max_lng": 2.48,
}

SUPPORTED_SHAPES = (
    "heart",
    "star",
    "circle",
    "triangle",
    "lightning",
    "eiffel",
    "crown",
    "infinity",
    "diamond",
    "butterfly",
)


class RoutingServiceError(RuntimeError):
    """Raised when the upstream routing engine fails or returns an invalid route."""


def validate_paris_coord(coord: Any, label: str) -> tuple[float, float]:
    """Validate and return (lat, lng) within greater Paris."""
    if not isinstance(coord, dict):
        raise ValueError(f"{label} must be an object with lat and lng")
    try:
        lat = float(coord["lat"])
        lng = float(coord["lng"])
    except (KeyError, TypeError, ValueError) as exc:
        raise ValueError(f"{label} must contain numeric lat and lng") from exc

    if not (
        PARIS_BOUNDS["min_lat"] <= lat <= PARIS_BOUNDS["max_lat"]
        and PARIS_BOUNDS["min_lng"] <= lng <= PARIS_BOUNDS["max_lng"]
    ):
        raise ValueError(f"{label} must be located within Paris")
    return lat, lng


def fetch_osrm_route(
    waypoints: list[tuple[float, float]],
    base_url: str,
    timeout_s: float = 10.0,
) -> dict[str, Any]:
    """Query pedestrian OSRM for a sequence of (lat, lng) waypoints."""
    if len(waypoints) < 2:
        raise ValueError("At least two waypoints are required for routing")

    coords_param = ";".join(f"{lng:.6f},{lat:.6f}" for lat, lng in waypoints)
    url = (
        f"{base_url.rstrip('/')}/route/v1/foot/{coords_param}"
        "?overview=full&geometries=geojson&steps=false"
    )
    req = urllib.request.Request(
        url,
        headers={
            "User-Agent": "ParisRun-ESILV/1.0",
            "Accept": "application/json",
        },
    )
    try:
        with urllib.request.urlopen(req, timeout=timeout_s) as resp:
            payload = json.loads(resp.read().decode("utf-8"))
    except (urllib.error.URLError, TimeoutError, json.JSONDecodeError) as exc:
        raise RoutingServiceError(f"OSRM request failed: {exc}") from exc

    if payload.get("code") != "Ok" or not payload.get("routes"):
        raise RoutingServiceError(
            f"OSRM returned no valid route (code={payload.get('code')})"
        )

    route = payload["routes"][0]
    geometry = route.get("geometry")
    if not isinstance(geometry, dict) or not geometry.get("coordinates"):
        raise RoutingServiceError("OSRM response missing route geometry")

    return {
        "distance_km": round(float(route["distance"]) / 1000.0, 2),
        "osrm_duration_min": round(float(route["duration"]) / 60.0, 1),
        "geometry": geometry,
    }


def _bearing_rad(origin_lat: float, origin_lng: float, lat: float, lng: float) -> float:
    dy = lat - origin_lat
    dx = (lng - origin_lng) * math.cos(math.radians(origin_lat))
    return math.atan2(dy, dx)


def _select_loop_monuments(
    start: tuple[float, float],
    target_km: float,
    radius_scale: float = 1.0,
) -> list[dict[str, Any]]:
    start_lat, start_lng = start
    desired_radius = max(0.35, (target_km / (2.7 * math.pi)) * radius_scale)
    num_stops = max(3, min(12, int(round(target_km / 2.8))))

    candidates: list[tuple[float, dict[str, Any]]] = []
    for m in PARIS_MONUMENTS:
        dist = haversine_km(start_lat, start_lng, m["lat"], m["lng"])
        if dist < 0.25:
            continue
        score = abs(dist - desired_radius)
        candidates.append((score, m))

    candidates.sort(key=lambda pair: pair[0])

    # Spread selected monuments across angular sectors around start to avoid backtracking.
    sector_picks: dict[int, tuple[float, dict[str, Any]]] = {}
    for score, m in candidates:
        angle = _bearing_rad(start_lat, start_lng, m["lat"], m["lng"])
        sector = int(((angle + math.pi) / (2.0 * math.pi)) * num_stops) % num_stops
        if sector not in sector_picks or score < sector_picks[sector][0]:
            sector_picks[sector] = (score, m)

    chosen = [pair[1] for pair in sector_picks.values()]
    if len(chosen) < 2:
        chosen = [m for _, m in candidates[: min(3, len(candidates))]]

    chosen.sort(key=lambda m: _bearing_rad(start_lat, start_lng, m["lat"], m["lng"]))
    return chosen


def _select_p2p_monuments(
    start: tuple[float, float],
    end: tuple[float, float],
    target_km: float,
    max_stops_override: int | None = None,
) -> list[dict[str, Any]]:
    s_lat, s_lng = start
    e_lat, e_lng = end
    direct_km = max(0.2, haversine_km(s_lat, s_lng, e_lat, e_lng))
    detour_budget = max(0.0, target_km - direct_km * 1.15)
    num_stops = (
        max_stops_override
        if max_stops_override is not None
        else max(1, min(10, int(round(1 + detour_budget / 2.0))))
    )
    if num_stops <= 0:
        return []

    cos_lat = math.cos(math.radians((s_lat + e_lat) / 2.0))
    vx = (e_lng - s_lng) * cos_lat
    vy = e_lat - s_lat
    v_len_sq = max(1e-9, vx * vx + vy * vy)

    scored: list[tuple[float, float, dict[str, Any]]] = []
    for m in PARIS_MONUMENTS:
        if (
            haversine_km(s_lat, s_lng, m["lat"], m["lng"]) < 0.18
            or haversine_km(e_lat, e_lng, m["lat"], m["lng"]) < 0.18
        ):
            continue
        mx = (m["lng"] - s_lng) * cos_lat
        my = m["lat"] - s_lat
        proj = (mx * vx + my * vy) / v_len_sq
        detour = (
            haversine_km(s_lat, s_lng, m["lat"], m["lng"])
            + haversine_km(m["lat"], m["lng"], e_lat, e_lng)
            - direct_km
        )
        corridor_penalty = 0.0 if -0.25 <= proj <= 1.25 else abs(proj - 0.5) * 3.0
        ideal_detour = detour_budget / max(1, num_stops)
        score = abs(detour - ideal_detour) + corridor_penalty
        scored.append((score, proj, m))

    scored.sort(key=lambda item: item[0])
    picked: list[tuple[float, dict[str, Any]]] = []
    for _, proj, m in scored:
        if all(
            haversine_km(m["lat"], m["lng"], p["lat"], p["lng"]) >= 0.45
            for _, p in picked
        ):
            picked.append((proj, m))
        if len(picked) >= num_stops:
            break

    picked.sort(key=lambda item: item[0])
    return [m for _, m in picked]


def generate_monument_route(
    mode: str,
    start: tuple[float, float],
    end: tuple[float, float] | None,
    target_distance_km: float,
    pace_min_per_km: float,
    base_url: str,
    timeout_s: float = 10.0,
) -> dict[str, Any]:
    """Generate a pedestrian Paris route passing through iconic landmarks."""
    if mode not in ("loop", "point_to_point"):
        raise ValueError("mode must be 'loop' or 'point_to_point'")
    if not (2.0 <= target_distance_km <= 42.2):
        raise ValueError("target_distance_km must be between 2.0 and 42.2")

    best_result: dict[str, Any] | None = None
    best_diff = float("inf")

    if mode == "loop":
        radius_scale = 1.0
        for _ in range(3):
            stops = _select_loop_monuments(start, target_distance_km, radius_scale)
            waypoints = [start] + [(m["lat"], m["lng"]) for m in stops] + [start]
            osrm = fetch_osrm_route(waypoints, base_url, timeout_s)
            diff = abs(osrm["distance_km"] - target_distance_km)
            if diff < best_diff:
                best_diff = diff
                best_result = {"osrm": osrm, "stops": stops, "waypoints": waypoints}
            if osrm["distance_km"] <= 0.1 or diff / target_distance_km <= 0.15:
                break
            ratio = target_distance_km / osrm["distance_km"]
            radius_scale = max(0.35, min(2.6, radius_scale * ratio))
    else:
        assert end is not None
        stops_count: int | None = None
        for _ in range(3):
            stops = _select_p2p_monuments(start, end, target_distance_km, stops_count)
            waypoints = [start] + [(m["lat"], m["lng"]) for m in stops] + [end]
            osrm = fetch_osrm_route(waypoints, base_url, timeout_s)
            diff = abs(osrm["distance_km"] - target_distance_km)
            if diff < best_diff:
                best_diff = diff
                best_result = {"osrm": osrm, "stops": stops, "waypoints": waypoints}
            if diff / target_distance_km <= 0.15:
                break
            current_count = len(stops)
            if osrm["distance_km"] < target_distance_km and current_count < 10:
                stops_count = current_count + 2
            elif osrm["distance_km"] > target_distance_km and current_count > 0:
                stops_count = max(0, current_count - 1)
            else:
                break

    assert best_result is not None
    osrm_data = best_result["osrm"]
    coordinates = osrm_data["geometry"]["coordinates"]
    traversed = find_monuments_along_route(coordinates, threshold_km=0.25)

    seen_ids = {m["id"] for m in traversed}
    for m in best_result["stops"]:
        if m["id"] not in seen_ids:
            traversed.append(
                {
                    "id": m["id"],
                    "name": m["name"],
                    "category": m["category"],
                    "lat": m["lat"],
                    "lng": m["lng"],
                }
            )
            seen_ids.add(m["id"])

    actual_km = osrm_data["distance_km"]
    duration_min = round(actual_km * pace_min_per_km, 1)
    waypoint_dicts = [{"lat": lat, "lng": lng} for lat, lng in best_result["waypoints"]]

    return {
        "mode": mode,
        "shape_type": None,
        "target_distance_km": round(target_distance_km, 2),
        "actual_distance_km": actual_km,
        "duration_min": duration_min,
        "monuments": traversed,
        "waypoints": waypoint_dicts,
        "geometry": osrm_data["geometry"],
        "exports": build_export_links(
            coordinates,
            waypoint_dicts,
            is_loop=(mode == "loop"),
        ),
    }


def _subdivide_closed_polygon(
    pts: list[tuple[float, float]],
    points_per_edge: int,
) -> list[tuple[float, float]]:
    """Insert intermediate vertices along each edge of a closed polygon for tighter street snapping."""
    if points_per_edge <= 1 or len(pts) < 2:
        return pts
    result: list[tuple[float, float]] = []
    n = len(pts)
    for i in range(n):
        x1, y1 = pts[i]
        x2, y2 = pts[(i + 1) % n]
        for step in range(points_per_edge):
            t = step / points_per_edge
            result.append((x1 + (x2 - x1) * t, y1 + (y2 - y1) * t))
    return result


def _raw_shape_xy(shape_type: str) -> tuple[list[tuple[float, float]], bool]:
    """Return high-finesse normalized (x, y) vertices in roughly [-1, 1] and whether closed."""
    if shape_type == "circle":
        pts = [
            (math.cos(2.0 * math.pi * i / 24), math.sin(2.0 * math.pi * i / 24))
            for i in range(24)
        ]
        return pts, True

    if shape_type == "triangle":
        base = [(0.0, 1.0), (0.866, -0.5), (-0.866, -0.5)]
        return _subdivide_closed_polygon(base, 6), True

    if shape_type == "star":
        base = []
        for i in range(10):
            angle = math.pi / 2.0 + i * (math.pi / 5.0)
            r = 1.0 if i % 2 == 0 else 0.42
            base.append((r * math.cos(angle), r * math.sin(angle)))
        return _subdivide_closed_polygon(base, 2), True

    if shape_type == "heart":
        ts = [2.0 * math.pi * i / 24 for i in range(24)]
        raw = [
            (
                16.0 * (math.sin(t) ** 3),
                13.0 * math.cos(t)
                - 5.0 * math.cos(2 * t)
                - 2.0 * math.cos(3 * t)
                - math.cos(4 * t),
            )
            for t in ts
        ]
        pts = [(x / 16.0, (y + 2.5) / 15.0) for x, y in raw]
        return pts, True

    if shape_type == "lightning":
        base = [
            (0.18, 1.0),
            (-0.48, 0.08),
            (0.04, 0.08),
            (-0.22, -1.0),
            (0.48, -0.05),
            (-0.04, -0.05),
        ]
        return _subdivide_closed_polygon(base, 3), True

    if shape_type == "eiffel":
        base = [
            (0.0, 1.0),
            (0.07, 0.55),
            (0.14, 0.12),
            (0.32, -0.35),
            (0.68, -0.92),
            (0.32, -0.92),
            (0.18, -0.55),
            (-0.18, -0.55),
            (-0.32, -0.92),
            (-0.68, -0.92),
            (-0.32, -0.35),
            (-0.14, 0.12),
            (-0.07, 0.55),
        ]
        return _subdivide_closed_polygon(base, 2), True

    if shape_type == "crown":
        base = [
            (-0.85, -0.65),
            (-0.95, 0.45),
            (-0.45, -0.05),
            (0.0, 0.78),
            (0.45, -0.05),
            (0.95, 0.45),
            (0.85, -0.65),
        ]
        return _subdivide_closed_polygon(base, 3), True

    if shape_type == "infinity":
        pts = []
        for i in range(24):
            t = 2.0 * math.pi * i / 24
            denom = 1.0 + math.sin(t) ** 2
            x = math.cos(t) / denom
            y = (math.sin(t) * math.cos(t)) / denom
            pts.append((x, y * 1.45))
        return pts, True

    if shape_type == "diamond":
        base = [
            (0.0, 1.0),
            (0.75, 0.0),
            (0.0, -1.0),
            (-0.75, 0.0),
        ]
        return _subdivide_closed_polygon(base, 5), True

    if shape_type == "butterfly":
        pts = []
        for i in range(26):
            t = 2.0 * math.pi * i / 26
            r = (
                math.exp(math.cos(t))
                - 2.0 * math.cos(4.0 * t)
                - (math.sin(t / 12.0) ** 5)
            )
            # Rotate 90 deg so wings sit horizontally
            x = (r * math.sin(t)) / 3.4
            y = (r * math.cos(t)) / 3.4
            pts.append((x, y))
        return pts, True

    raise ValueError(f"Unsupported shape_type: {shape_type}")


def generate_shape_points(
    shape_type: str,
    center_lat: float,
    center_lng: float,
    scale_km: float,
    rotation_deg: float = 0.0,
) -> list[tuple[float, float]]:
    """Transform a normalized shape into WGS84 (lat, lng) vertices centered in Paris."""
    if shape_type not in SUPPORTED_SHAPES:
        raise ValueError(f"shape_type must be one of: {', '.join(SUPPORTED_SHAPES)}")
    if not (0.5 <= scale_km <= 12.0):
        raise ValueError("scale_km must be between 0.5 and 12.0")

    raw_pts, is_closed = _raw_shape_xy(shape_type)
    theta = math.radians(-rotation_deg)
    cos_t = math.cos(theta)
    sin_t = math.sin(theta)
    radius_km = scale_km / 2.0
    cos_lat = math.cos(math.radians(center_lat))

    coords: list[tuple[float, float]] = []
    for x, y in raw_pts:
        rx = (x * cos_t - y * sin_t) * radius_km
        ry = (x * sin_t + y * cos_t) * radius_km
        lat = center_lat + (ry / 111.32)
        lng = center_lng + (rx / (111.32 * cos_lat))
        coords.append((round(lat, 6), round(lng, 6)))

    if is_closed and coords:
        coords.append(coords[0])
    return coords


def generate_shape_route(
    shape_type: str,
    center: tuple[float, float],
    scale_km: float,
    rotation_deg: float,
    pace_min_per_km: float,
    base_url: str,
    timeout_s: float = 10.0,
) -> dict[str, Any]:
    """Generate a street-snapped GPS Art running route from a geometric shape."""
    center_lat, center_lng = center
    shape_waypoints = generate_shape_points(
        shape_type=shape_type,
        center_lat=center_lat,
        center_lng=center_lng,
        scale_km=scale_km,
        rotation_deg=rotation_deg,
    )
    osrm = fetch_osrm_route(shape_waypoints, base_url, timeout_s)
    coordinates = osrm["geometry"]["coordinates"]
    traversed = find_monuments_along_route(coordinates, threshold_km=0.25)
    actual_km = osrm["distance_km"]
    duration_min = round(actual_km * pace_min_per_km, 1)
    waypoint_dicts = [{"lat": lat, "lng": lng} for lat, lng in shape_waypoints]

    return {
        "mode": "shape",
        "shape_type": shape_type,
        "target_distance_km": None,
        "actual_distance_km": actual_km,
        "duration_min": duration_min,
        "monuments": traversed,
        "waypoints": waypoint_dicts,
        "geometry": osrm["geometry"],
        "exports": build_export_links(coordinates, waypoint_dicts, is_loop=True),
    }


def build_export_links(
    coordinates: list[list[float]],
    key_waypoints: list[dict[str, float]],
    is_loop: bool,
) -> dict[str, str]:
    """Build Google Maps and Apple Maps pedestrian navigation URLs with raw coordinates."""
    if len(key_waypoints) >= 2:
        pts = [(float(w["lat"]), float(w["lng"])) for w in key_waypoints]
    elif len(coordinates) >= 2:
        pts = [(float(c[1]), float(c[0])) for c in coordinates]
    else:
        return {"google_maps_url": "", "apple_maps_url": ""}

    origin = pts[0]
    destination = pts[-1]
    intermediates = pts[1:-1]

    # Google Maps URL supports up to 8 intermediate waypoints cleanly.
    g_mids = intermediates
    if len(g_mids) > 8:
        step = len(g_mids) / 8.0
        g_mids = [g_mids[int(i * step)] for i in range(8)]

    g_params: dict[str, str] = {
        "api": "1",
        "origin": f"{origin[0]:.6f},{origin[1]:.6f}",
        "destination": f"{destination[0]:.6f},{destination[1]:.6f}",
        "travelmode": "walking",
    }
    if g_mids:
        g_params["waypoints"] = "|".join(
            f"{lat:.6f},{lng:.6f}" for lat, lng in g_mids
        )
    google_url = (
        "https://www.google.com/maps/dir/?"
        + urllib.parse.urlencode(g_params, safe=",|")
    )

    # Apple Maps requires raw unencoded commas and uses "+to:" to chain multiple stops.
    a_mids = intermediates
    if len(a_mids) > 6:
        step = len(a_mids) / 6.0
        a_mids = [a_mids[int(i * step)] for i in range(6)]

    origin_str = f"{origin[0]:.6f},{origin[1]:.6f}"
    if is_loop and a_mids:
        # Close loop cleanly through stops back to origin
        daddr_chain = "+to:".join(
            [f"{lat:.6f},{lng:.6f}" for lat, lng in a_mids] + [origin_str]
        )
    elif a_mids:
        daddr_chain = "+to:".join(
            [f"{lat:.6f},{lng:.6f}" for lat, lng in a_mids]
            + [f"{destination[0]:.6f},{destination[1]:.6f}"]
        )
    else:
        daddr_chain = f"{destination[0]:.6f},{destination[1]:.6f}"

    apple_url = (
        f"https://maps.apple.com/?saddr={origin_str}&daddr={daddr_chain}&dirflg=w"
    )

    return {
        "google_maps_url": google_url,
        "apple_maps_url": apple_url,
    }
