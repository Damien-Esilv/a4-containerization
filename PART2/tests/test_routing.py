import pytest

from app import routing
from app.monuments import PARIS_MONUMENTS, find_monuments_along_route, haversine_km


def test_haversine_paris_distance_reasonable():
    # Notre-Dame to Eiffel Tower is ~4.1 km
    d = haversine_km(48.8530, 2.3499, 48.8584, 2.2945)
    assert 3.8 <= d <= 4.5


def test_find_monuments_along_route_detects_nearby():
    coords = [
        [2.3499, 48.8530],  # Notre-Dame
        [2.3376, 48.8606],  # Louvre
    ]
    found = find_monuments_along_route(coords, threshold_km=0.25)
    ids = [m["id"] for m in found]
    assert "notre-dame" in ids
    assert "louvre" in ids


@pytest.mark.parametrize("shape_type", routing.SUPPORTED_SHAPES)
def test_generate_shape_points_high_finesse_and_in_paris(shape_type: str):
    pts = routing.generate_shape_points(
        shape_type=shape_type,
        center_lat=48.8606,
        center_lng=2.3376,
        scale_km=2.5,
        rotation_deg=30.0,
    )
    assert len(pts) >= 15
    assert pts[0] == pts[-1]
    for lat, lng in pts:
        assert 48.80 <= lat <= 48.92
        assert 2.25 <= lng <= 2.42


def test_build_export_links_loop_and_raw_apple_maps_coords():
    coords = [[2.3499, 48.8530], [2.3376, 48.8606], [2.3212, 48.8656], [2.3499, 48.8530]]
    waypoints = [
        {"lat": 48.8530, "lng": 2.3499},
        {"lat": 48.8606, "lng": 2.3376},
        {"lat": 48.8656, "lng": 2.3212},
        {"lat": 48.8530, "lng": 2.3499},
    ]
    loop_links = routing.build_export_links(coords, waypoints, is_loop=True)
    assert "travelmode=walking" in loop_links["google_maps_url"]
    assert "waypoints=" in loop_links["google_maps_url"]
    assert "%2C" not in loop_links["apple_maps_url"]
    assert "saddr=48.853000,2.349900" in loop_links["apple_maps_url"]
    assert "+to:" in loop_links["apple_maps_url"]
    assert "dirflg=w" in loop_links["apple_maps_url"]


def test_paris_monuments_catalog_has_expected_entries():
    assert len(PARIS_MONUMENTS) >= 28
    ids = {m["id"] for m in PARIS_MONUMENTS}
    assert {
        "tour-eiffel",
        "louvre",
        "notre-dame",
        "arc-de-triomphe",
        "bois-boulogne",
        "bois-vincennes",
    }.issubset(ids)
