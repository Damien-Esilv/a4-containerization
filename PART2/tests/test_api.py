from app import database, routing


def _fake_osrm(waypoints, _base_url, _timeout):
    coords = [[lng, lat] for lat, lng in waypoints]
    return {
        "distance_km": 7.8,
        "osrm_duration_min": 55.0,
        "geometry": {"type": "LineString", "coordinates": coords},
    }


def test_health_is_process_only(client, monkeypatch):
    def fail_if_called(_settings):
        raise AssertionError("healthz must not query PostgreSQL")

    monkeypatch.setattr(database, "check_database", fail_if_called)
    response = client.get("/healthz")
    assert response.status_code == 200
    assert response.get_json() == {
        "application": "parisrun-api",
        "status": "ok",
    }


def test_ready_reports_database_state(client, monkeypatch):
    monkeypatch.setattr(database, "check_database", lambda _settings: True)
    ready = client.get("/readyz")
    assert ready.status_code == 200
    assert ready.get_json()["status"] == "ready"

    monkeypatch.setattr(database, "check_database", lambda _settings: False)
    unavailable = client.get("/readyz")
    assert unavailable.status_code == 503
    assert unavailable.get_json()["status"] == "not_ready"


def test_version_exposes_release_identity_without_secrets(client):
    response = client.get("/version")
    assert response.status_code == 200
    assert response.get_json() == {
        "application": "parisrun-api",
        "environment": "test",
        "git_sha": "abc123def456",
        "version": "1.0.0",
    }


def test_list_monuments(client):
    response = client.get("/api/monuments")
    assert response.status_code == 200
    monuments = response.get_json()["monuments"]
    assert len(monuments) >= 20


def test_generate_loop_point_to_point_and_shape_routes(client, monkeypatch):
    monkeypatch.setattr(routing, "fetch_osrm_route", _fake_osrm)

    loop_res = client.post(
        "/api/routes/generate",
        json={
            "mode": "loop",
            "start": {"lat": 48.8530, "lng": 2.3499},
            "target_distance_km": 8.0,
        },
    )
    assert loop_res.status_code == 200
    loop_json = loop_res.get_json()
    assert loop_json["mode"] == "loop"
    assert loop_json["actual_distance_km"] == 7.8
    assert "google_maps_url" in loop_json["exports"]
    assert "apple_maps_url" in loop_json["exports"]

    p2p_res = client.post(
        "/api/routes/generate",
        json={
            "mode": "point_to_point",
            "start": {"lat": 48.8584, "lng": 2.2945},
            "end": {"lat": 48.8606, "lng": 2.3376},
            "target_distance_km": 7.5,
        },
    )
    assert p2p_res.status_code == 200
    assert p2p_res.get_json()["mode"] == "point_to_point"

    shape_res = client.post(
        "/api/routes/generate",
        json={
            "mode": "shape",
            "shape_type": "eiffel",
            "center": {"lat": 48.8606, "lng": 2.3376},
            "scale_km": 2.5,
            "rotation_deg": 15,
        },
    )
    assert shape_res.status_code == 200
    shape_json = shape_res.get_json()
    assert shape_json["mode"] == "shape"
    assert shape_json["shape_type"] == "eiffel"

    marathon_res = client.post(
        "/api/routes/generate",
        json={
            "mode": "loop",
            "start": {"lat": 48.8530, "lng": 2.3499},
            "target_distance_km": 42.0,
        },
    )
    assert marathon_res.status_code == 200
    assert marathon_res.get_json()["target_distance_km"] == 42.0


def test_generate_route_validation_and_upstream_error(client, monkeypatch):
    assert client.post("/api/routes/generate", json={"mode": "invalid"}).status_code == 400
    assert (
        client.post(
            "/api/routes/generate",
            json={
                "mode": "loop",
                "start": {"lat": 40.0, "lng": 2.35},  # Outside Paris
                "target_distance_km": 8.0,
            },
        ).status_code
        == 400
    )

    def fail_osrm(_waypoints, _base_url, _timeout):
        raise routing.RoutingServiceError("upstream timeout")

    monkeypatch.setattr(routing, "fetch_osrm_route", fail_osrm)
    res = client.post(
        "/api/routes/generate",
        json={
            "mode": "shape",
            "shape_type": "circle",
            "center": {"lat": 48.8606, "lng": 2.3376},
            "scale_km": 2.0,
        },
    )
    assert res.status_code == 502
    assert res.get_json()["error"] == "routing_unavailable"


def test_route_crud_lifecycle(client, monkeypatch):
    sample_route = {
        "id": 42,
        "name": "Boucle Louvre",
        "mode": "loop",
        "shape_type": None,
        "target_distance_km": 8.0,
        "actual_distance_km": 7.9,
        "duration_min": 43.5,
        "monuments": [{"id": "louvre", "name": "Pyramide du Louvre", "lat": 48.8606, "lng": 2.3376}],
        "waypoints": [{"lat": 48.8606, "lng": 2.3376}, {"lat": 48.8530, "lng": 2.3499}],
        "geometry": {"type": "LineString", "coordinates": [[2.3376, 48.8606], [2.3499, 48.8530]]},
        "created_at": "2026-11-30T18:00:00Z",
    }
    monkeypatch.setattr(database, "create_route", lambda _s, _d: dict(sample_route))
    monkeypatch.setattr(database, "list_routes", lambda _s: [sample_route])
    monkeypatch.setattr(database, "get_route", lambda _s, rid: dict(sample_route) if rid == 42 else None)
    monkeypatch.setattr(database, "delete_route", lambda _s, rid: rid == 42)

    created = client.post(
        "/api/routes",
        json={
            "name": "Boucle Louvre",
            "mode": "loop",
            "actual_distance_km": 7.9,
            "duration_min": 43.5,
            "waypoints": sample_route["waypoints"],
            "geometry": sample_route["geometry"],
        },
    )
    assert created.status_code == 201
    assert created.get_json()["id"] == 42
    assert "exports" in created.get_json()

    listed = client.get("/api/routes")
    assert listed.status_code == 200
    assert len(listed.get_json()["routes"]) == 1

    fetched = client.get("/api/routes/42")
    assert fetched.status_code == 200
    assert fetched.get_json()["name"] == "Boucle Louvre"

    assert client.get("/api/routes/999").status_code == 404

    deleted = client.delete("/api/routes/42")
    assert deleted.status_code == 200
    assert deleted.get_json() == {"deleted": True, "id": 42}
    assert client.delete("/api/routes/999").status_code == 404
