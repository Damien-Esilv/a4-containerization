CREATE TABLE IF NOT EXISTS routes (
    id BIGSERIAL PRIMARY KEY,
    name VARCHAR(120) NOT NULL,
    mode VARCHAR(20) NOT NULL CHECK (mode IN ('loop', 'point_to_point', 'shape')),
    shape_type VARCHAR(30),
    target_distance_km DOUBLE PRECISION,
    actual_distance_km DOUBLE PRECISION NOT NULL,
    duration_min DOUBLE PRECISION NOT NULL,
    monuments JSONB NOT NULL DEFAULT '[]'::jsonb,
    waypoints JSONB NOT NULL DEFAULT '[]'::jsonb,
    geometry JSONB NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP
);

CREATE INDEX IF NOT EXISTS idx_routes_created_at ON routes (created_at DESC);
