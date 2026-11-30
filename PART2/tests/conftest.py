import pytest

from app import create_app
from app.config import Settings


@pytest.fixture
def settings() -> Settings:
    return Settings(
        application_name="parisrun-api",
        app_version="1.0.0",
        git_sha="abc123def456",
        environment="test",
        log_level="WARNING",
        database_host="postgres",
        database_port=5432,
        postgres_db="parisrun_db",
        postgres_user="parisrun_user",
        postgres_password="unit-test-only",
        osrm_base_url="https://routing.openstreetmap.de/routed-foot",
        osrm_timeout_s=5.0,
    )


@pytest.fixture
def app(settings):
    application = create_app(settings)
    application.config.update(TESTING=True)
    return application


@pytest.fixture
def client(app):
    return app.test_client()
