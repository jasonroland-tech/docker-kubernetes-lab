import os
from unittest import mock

import pytest

from app import app as flask_app


@pytest.fixture
def client():
    flask_app.config["TESTING"] = True
    return flask_app.test_client()


def test_index_reports_service_and_version(client):
    body = client.get("/").get_json()
    assert body["service"] == "lakeview-patient-portal"
    assert "version" in body


def test_health(client):
    resp = client.get("/health")
    assert resp.status_code == 200
    assert resp.get_json() == {"status": "ok"}


def test_db_not_configured(client):
    with mock.patch.dict(os.environ, {}, clear=True):
        assert client.get("/db").status_code == 503


def test_db_failure_does_not_leak_details(client):
    env = {"DB_HOST": "secret-host.internal", "DB_USER": "admin", "DB_PASSWORD": "x"}
    with mock.patch.dict(os.environ, env), mock.patch("app.psycopg.connect", side_effect=OSError("secret-host.internal refused")):
        resp = client.get("/db")
    assert resp.status_code == 503
    assert "secret-host" not in resp.get_data(as_text=True)


def test_db_connected(client):
    env = {"DB_HOST": "db", "DB_USER": "u", "DB_PASSWORD": "p"}
    conn = mock.MagicMock()
    conn.__enter__.return_value.execute.return_value.fetchone.return_value = ("16.4",)
    with mock.patch.dict(os.environ, env), mock.patch("app.psycopg.connect", return_value=conn):
        body = client.get("/db").get_json()
    assert body == {"database": "connected", "postgres": "16.4"}


def test_report_is_capped(client):
    body = client.get("/report?rounds=99999999").get_json()
    assert body["rounds"] == 200000
    assert len(body["checksum"]) == 12
