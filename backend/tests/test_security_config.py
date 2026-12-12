from datetime import timedelta
import os
import subprocess
import sys

import jwt
import pytest

from security import ALGORITHM, SECRET_KEY, create_access_token


@pytest.mark.parametrize("value", [None, "invalid"])
def test_app_rejects_missing_or_invalid_secret(value):
    env = os.environ.copy()
    env.pop("SECRET_KEY")
    if value is not None:
        env["SECRET_KEY"] = value
    result = subprocess.run(
        [sys.executable, "-c", "import main"], env=env, capture_output=True, text=True,
    )
    assert result.returncode != 0
    assert "SECRET_KEY must be" in result.stderr


def test_signed_expiring_jwt_and_rejection(client):
    claims = {"sub": "synthetic-user", "roles": []}
    valid = create_access_token(claims)
    expired = create_access_token(claims, timedelta(seconds=-1))
    modified = valid[: valid.rindex(".") + 1] + "invalid"
    missing_exp = jwt.encode(
        {**claims, "iss": "amazonfish", "aud": "amazonfish-api"},
        SECRET_KEY,
        algorithm=ALGORITHM,
    )
    request = lambda token: client.get("/api/v1/auth/me", headers={"Authorization": "Bearer " + token})
    assert request(valid).status_code == 200
    for rejected in (expired, modified, missing_exp, "invalid"):
        assert request(rejected).status_code == 401


@pytest.mark.parametrize("origin, allowed", [("http://localhost:3000", True), ("https://example.invalid", False)])
def test_preflight_uses_origin_allowlist(client, origin, allowed):
    response = client.options("/api/v1/auth/me", headers={
        "Origin": origin, "Access-Control-Request-Method": "GET",
        "Access-Control-Request-Headers": "authorization",
    })
    assert (response.headers.get("access-control-allow-origin") == origin) is allowed
    assert "access-control-allow-credentials" not in response.headers
