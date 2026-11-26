"""Lakeview patient portal (demo). Small on purpose: the lab is about containers, not the app."""
import os

import psycopg
from flask import Flask, jsonify

app = Flask(__name__)

SERVICE = "lakeview-patient-portal"
VERSION = os.environ.get("APP_VERSION", "local")


@app.get("/")
def index():
    return jsonify(service=SERVICE, environment=os.environ.get("APP_ENV", "local"), version=VERSION)


@app.get("/health")
def health():
    return jsonify(status="ok")


@app.get("/db")
def db():
    """Proves the container can reach RDS with the password injected from Secrets Manager."""
    if not os.environ.get("DB_HOST"):
        return jsonify(database="not configured"), 503
    try:
        with psycopg.connect(
            host=os.environ["DB_HOST"],
            dbname=os.environ.get("DB_NAME", "portal"),
            user=os.environ["DB_USER"],
            password=os.environ["DB_PASSWORD"],
            sslmode=os.environ.get("DB_SSLMODE", "require"),  # "disable" for the local Postgres container
            connect_timeout=3,
        ) as conn:
            server_version = conn.execute("SHOW server_version").fetchone()[0]
        return jsonify(database="connected", postgres=server_version)
    except Exception:  # never echo connection errors: they can leak hostnames or usernames
        app.logger.exception("database check failed")
        return jsonify(database="unavailable"), 503
