from datetime import timedelta
import os
import subprocess
import sys

import jwt
import pytest

from security import ALGORITHM, SECRET_KEY, create_access_token
from models import Usuario, UsuarioRol, Rol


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


def test_signed_expiring_jwt_and_rejection(client, db):
    user = db.query(Usuario).filter_by(username="client_test").one()
    claims = {"sub": user.id_usuario, "roles": []}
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


def test_users_and_roles_require_admin_for_mutations(client, auth_headers, vendor_auth_headers, client_auth_headers):
    assert client.get("/api/v1/usuarios/", headers=auth_headers).status_code == 200
    assert client.get("/api/v1/usuarios/", headers=vendor_auth_headers).status_code == 200
    assert client.get("/api/v1/usuarios/", headers=client_auth_headers).status_code == 403
    for headers in (vendor_auth_headers, client_auth_headers):
        assert client.post("/api/v1/roles/", headers=headers, json={}).status_code == 403
        assert client.post("/api/v1/usuarios/", headers=headers, json={}).status_code == 403
    assert client.get("/api/v1/roles/", headers=auth_headers).status_code == 200


def test_role_revocation_applies_to_previously_issued_token(client, db, auth_headers):
    assert client.get("/api/v1/roles/", headers=auth_headers).status_code == 200
    admin = db.query(Usuario).filter_by(username="admin_test").one()
    role = db.query(Rol).filter_by(nombre="administrador").one()
    assignment = db.query(UsuarioRol).filter_by(id_usuario=admin.id_usuario, id_rol=role.id_rol).one()
    assignment.estado = False
    db.flush()
    assert client.get("/api/v1/roles/", headers=auth_headers).status_code == 403

def test_partner_cannot_create_order_for_another_user(client, db, client_auth_headers):
    admin = db.query(Usuario).filter_by(username="admin_test").one()
    response = client.post("/api/v1/pedidos/", headers=client_auth_headers,
                           json={"id_usuario": admin.id_usuario, "detalles": []})
    assert response.status_code == 403
    assert client.get("/api/v1/personas/", headers=client_auth_headers).status_code == 403
    assert client.post("/api/v1/productos/insumo", headers=client_auth_headers, json={}).status_code == 403


def test_explicit_admin_provisioning_uses_a_password_hash(client, db):
    from provision import provision
    from security import verify_password

    username, password = "new_local_admin", "SyntheticLocal2026!"
    provision(db, username, "new-local-admin@example.invalid", "synthetic-profile", password)
    db.flush()
    user = db.query(Usuario).filter_by(username=username).one()
    assert user.password_hash != password
    assert verify_password(password, user.password_hash)
    with pytest.raises(ValueError):
        provision(db, username, "new-local-admin@example.invalid", "synthetic-profile", password)
