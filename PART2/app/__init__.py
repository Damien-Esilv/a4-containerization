from __future__ import annotations

import time
import uuid

from flask import Flask, g, jsonify, request
from werkzeug.exceptions import BadRequest, HTTPException

from . import database, monuments, routing
from .config import Settings
from .logging_config import configure_logging


def create_app(settings: Settings | None = None) -> Flask:
    settings = settings or Settings.from_environment()
    configure_logging(settings.log_level)

    app = Flask(__name__)
    app.config.update(
        MAX_CONTENT_LENGTH=512 * 1024,
        SETTINGS=settings,
    )

    @app.before_request
    def start_request() -> None:
        supplied = request.headers.get("X-Request-ID", "")
        g.request_id = supplied[:128] if supplied.isprintable() else ""
        if not g.request_id:
            g.request_id = str(uuid.uuid4())
        g.started_at = time.monotonic()

    @app.after_request
    def record_request(response):
        duration_ms = round((time.monotonic() - g.started_at) * 1_000, 2)
        app.logger.info(
            "request_complete",
            extra={
                "event": "request_complete",
                "request_id": g.request_id,
                "method": request.method,
                "path": request.path,
                "status": response.status_code,
                "duration_ms": duration_ms,
            },
        )
        response.headers["X-Request-ID"] = g.request_id
        return response

    @app.get("/healthz")
    def healthz():
        return jsonify(status="ok", application=settings.application_name)

    @app.get("/readyz")
    def readyz():
        if database.check_database(settings):
            return jsonify(status="ready", dependency="postgres")
        app.logger.warning(
            "readiness_failed",
            extra={"event": "readiness_failed", "dependency": "postgres"},
        )
        return jsonify(status="not_ready", dependency="postgres"), 503

    @app.get("/version")
    def version():
        return jsonify(
            application=settings.application_name,
            version=settings.app_version,
            git_sha=settings.git_sha,
            environment=settings.environment,
        )

    @app.get("/api/monuments")
    def list_monuments():
        return jsonify(monuments=monuments.PARIS_MONUMENTS)

    @app.post("/api/routes/generate")
    def generate_route():
        payload = request.get_json(silent=False)
        if not isinstance(payload, dict):
            raise BadRequest("JSON object required")

        mode = payload.get("mode")
        try:
            pace = float(payload.get("pace_min_per_km", 5.5))
        except (TypeError, ValueError) as exc:
            raise BadRequest("pace_min_per_km must be numeric") from exc
        if not (3.0 <= pace <= 12.0):
            raise BadRequest("pace_min_per_km must be between 3.0 and 12.0")

        try:
            if mode in ("loop", "point_to_point"):
                start = routing.validate_paris_coord(payload.get("start"), "start")
                end = (
                    routing.validate_paris_coord(payload.get("end"), "end")
                    if mode == "point_to_point"
                    else None
                )
                target_distance_km = float(payload.get("target_distance_km", 6.0))
                result = routing.generate_monument_route(
                    mode=mode,
                    start=start,
                    end=end,
                    target_distance_km=target_distance_km,
                    pace_min_per_km=pace,
                    base_url=settings.osrm_base_url,
                    timeout_s=settings.osrm_timeout_s,
                )
            elif mode == "shape":
                shape_type = payload.get("shape_type")
                if not isinstance(shape_type, str):
                    raise ValueError("shape_type is required")
                center = routing.validate_paris_coord(payload.get("center"), "center")
                scale_km = float(payload.get("scale_km", 2.5))
                rotation_deg = float(payload.get("rotation_deg", 0.0))
                result = routing.generate_shape_route(
                    shape_type=shape_type,
                    center=center,
                    scale_km=scale_km,
                    rotation_deg=rotation_deg,
                    pace_min_per_km=pace,
                    base_url=settings.osrm_base_url,
                    timeout_s=settings.osrm_timeout_s,
                )
            else:
                raise BadRequest("mode must be 'loop', 'point_to_point', or 'shape'")
        except ValueError as exc:
            raise BadRequest(str(exc)) from exc

        return jsonify(result)

    @app.get("/api/routes")
    def list_routes():
        return jsonify(routes=database.list_routes(settings))

    @app.post("/api/routes")
    def save_route():
        payload = request.get_json(silent=False)
        if not isinstance(payload, dict):
            raise BadRequest("JSON object required")

        name = payload.get("name")
        if not isinstance(name, str) or not 1 <= len(name.strip()) <= 120:
            raise BadRequest("name must contain between 1 and 120 characters")

        mode = payload.get("mode")
        if mode not in ("loop", "point_to_point", "shape"):
            raise BadRequest("mode must be 'loop', 'point_to_point', or 'shape'")

        geometry = payload.get("geometry")
        if (
            not isinstance(geometry, dict)
            or geometry.get("type") != "LineString"
            or not isinstance(geometry.get("coordinates"), list)
            or len(geometry["coordinates"]) < 2
        ):
            raise BadRequest("geometry must be a GeoJSON LineString with coordinates")

        try:
            actual_distance_km = float(payload["actual_distance_km"])
            duration_min = float(payload["duration_min"])
        except (KeyError, TypeError, ValueError) as exc:
            raise BadRequest(
                "actual_distance_km and duration_min must be numeric"
            ) from exc

        target_raw = payload.get("target_distance_km")
        target_distance_km = float(target_raw) if target_raw is not None else None

        shape_type = payload.get("shape_type")
        if shape_type is not None and not isinstance(shape_type, str):
            raise BadRequest("shape_type must be a string or null")

        monuments_list = payload.get("monuments", [])
        waypoints_list = payload.get("waypoints", [])
        if not isinstance(monuments_list, list) or not isinstance(waypoints_list, list):
            raise BadRequest("monuments and waypoints must be arrays")

        route = database.create_route(
            settings,
            {
                "name": name.strip(),
                "mode": mode,
                "shape_type": shape_type,
                "target_distance_km": target_distance_km,
                "actual_distance_km": actual_distance_km,
                "duration_min": duration_min,
                "monuments": monuments_list,
                "waypoints": waypoints_list,
                "geometry": geometry,
            },
        )
        route["exports"] = routing.build_export_links(
            geometry["coordinates"],
            waypoints_list,
            is_loop=(mode in ("loop", "shape")),
        )
        return jsonify(route), 201

    @app.get("/api/routes/<int:route_id>")
    def get_route(route_id: int):
        route = database.get_route(settings, route_id)
        if route is None:
            return jsonify(error="not_found"), 404
        coords = (route.get("geometry") or {}).get("coordinates", [])
        waypoints = route.get("waypoints") or []
        route["exports"] = routing.build_export_links(
            coords,
            waypoints,
            is_loop=(route["mode"] in ("loop", "shape")),
        )
        return jsonify(route)

    @app.delete("/api/routes/<int:route_id>")
    def delete_route(route_id: int):
        if not database.delete_route(settings, route_id):
            return jsonify(error="not_found"), 404
        return jsonify(deleted=True, id=route_id)

    @app.errorhandler(BadRequest)
    def bad_request(error: BadRequest):
        return jsonify(error="bad_request", message=error.description), 400

    @app.errorhandler(routing.RoutingServiceError)
    def routing_unavailable(error: routing.RoutingServiceError):
        app.logger.warning("routing_upstream_error: %s", error)
        return jsonify(error="routing_unavailable", message=str(error)), 502

    @app.errorhandler(413)
    def payload_too_large(_error):
        return jsonify(error="payload_too_large"), 413

    @app.errorhandler(Exception)
    def unexpected_error(error: Exception):
        if isinstance(error, HTTPException):
            return error
        app.logger.exception(
            "unhandled_request_error",
            extra={"event": "unhandled_request_error"},
        )
        return jsonify(error="internal_error"), 500

    return app
