from __future__ import annotations

from typing import Any

import psycopg
from psycopg.rows import dict_row
from psycopg.types.json import Jsonb

from .config import Settings


def _connection_parameters(settings: Settings) -> dict[str, Any]:
    return {
        "host": settings.database_host,
        "port": settings.database_port,
        "dbname": settings.postgres_db,
        "user": settings.postgres_user,
        "password": settings.postgres_password,
        "connect_timeout": 3,
        "application_name": settings.application_name,
        "row_factory": dict_row,
    }


def check_database(settings: Settings) -> bool:
    try:
        with psycopg.connect(**_connection_parameters(settings)) as connection:
            with connection.cursor() as cursor:
                cursor.execute("SELECT 1")
                cursor.fetchone()
        return True
    except psycopg.Error:
        return False


def list_routes(settings: Settings) -> list[dict[str, Any]]:
    with psycopg.connect(**_connection_parameters(settings)) as connection:
        with connection.cursor() as cursor:
            cursor.execute(
                """
                SELECT id, name, mode, shape_type, target_distance_km,
                       actual_distance_km, duration_min, monuments, created_at
                FROM routes
                ORDER BY created_at DESC, id DESC
                LIMIT 100
                """
            )
            return list(cursor.fetchall())


def get_route(settings: Settings, route_id: int) -> dict[str, Any] | None:
    with psycopg.connect(**_connection_parameters(settings)) as connection:
        with connection.cursor() as cursor:
            cursor.execute(
                """
                SELECT id, name, mode, shape_type, target_distance_km,
                       actual_distance_km, duration_min, monuments,
                       waypoints, geometry, created_at
                FROM routes
                WHERE id = %s
                """,
                (route_id,),
            )
            return cursor.fetchone()


def create_route(settings: Settings, route_data: dict[str, Any]) -> dict[str, Any]:
    with psycopg.connect(**_connection_parameters(settings)) as connection:
        with connection.cursor() as cursor:
            cursor.execute(
                """
                INSERT INTO routes (
                    name, mode, shape_type, target_distance_km,
                    actual_distance_km, duration_min, monuments, waypoints, geometry
                )
                VALUES (%s, %s, %s, %s, %s, %s, %s, %s, %s)
                RETURNING id, name, mode, shape_type, target_distance_km,
                          actual_distance_km, duration_min, monuments,
                          waypoints, geometry, created_at
                """,
                (
                    route_data["name"],
                    route_data["mode"],
                    route_data.get("shape_type"),
                    route_data.get("target_distance_km"),
                    route_data["actual_distance_km"],
                    route_data["duration_min"],
                    Jsonb(route_data.get("monuments", [])),
                    Jsonb(route_data.get("waypoints", [])),
                    Jsonb(route_data["geometry"]),
                ),
            )
            route = cursor.fetchone()
        connection.commit()
    assert route is not None
    return route


def delete_route(settings: Settings, route_id: int) -> bool:
    with psycopg.connect(**_connection_parameters(settings)) as connection:
        with connection.cursor() as cursor:
            cursor.execute("DELETE FROM routes WHERE id = %s RETURNING id", (route_id,))
            deleted = cursor.fetchone() is not None
        connection.commit()
    return deleted
