import pytest

from tests.conftest import POSTGRES_TEST_URL, fixture_id

from models import Pedido, Usuario, UsuarioRol
from security import verify_password


PAYLOADS = [
    "' OR '1'='1' --",
    "admin'--",
    "'; DROP TABLE usuarios; --",
    "1 UNION SELECT NULL --",
]


def _assert_no_internal_details(response):
    lowered = response.text.lower()
    for forbidden in ("traceback", "sqlalchemy", "operationalerror", "select *"):
        assert forbidden not in lowered


def _assert_users_unchanged(db, expected_count):
    assert db.query(Usuario).count() == expected_count
    assert db.query(Usuario).filter(Usuario.username == "admin_test").one_or_none()


@pytest.mark.parametrize("payload", PAYLOADS)
def test_malicious_login_is_literal_data_and_never_returns_token(client, db, payload):
    count = db.query(Usuario).count()
    response = client.post(
        "/api/v1/auth/login",
        json={"username": payload, "password": "irrelevant"},
    )
    assert response.status_code == 401
    assert "access_token" not in response.text
    _assert_no_internal_details(response)
    _assert_users_unchanged(db, count)


def test_admin_comment_payload_does_not_skip_password_verification(client, db):
    response = client.post(
        "/api/v1/auth/login",
        json={"username": "admin'--", "password": "admin123"},
    )
    assert response.status_code == 401
    assert "access_token" not in response.text
    assert verify_password(
        "admin123",
        db.query(Usuario).filter(Usuario.username == "admin_test").one().password_hash,
    )


@pytest.mark.parametrize("field", ["username", "identificacion", "correo"])
def test_recovery_injection_does_not_modify_another_user(client, db, field):
    user = db.query(Usuario).filter(Usuario.username == "client_test").one()
    old_hash = user.password_hash
    count = db.query(Usuario).count()
    payload = {
        "username": "client_test",
        "identificacion": "7777777777",
        "correo": "client@test.amazonfish.com",
        "new_password": "Safe2026!",
    }
    payload[field] = "' OR '1'='1' --"
    response = client.post("/api/v1/auth/recover-password", json=payload)
    assert response.status_code == 410
    _assert_no_internal_details(response)
    db.refresh(user)
    assert user.password_hash == old_hash
    _assert_users_unchanged(db, count)


@pytest.mark.parametrize("payload", [PAYLOADS[0], PAYLOADS[3]])
def test_malicious_user_id_returns_controlled_not_found(
    client, db, auth_headers, payload
):
    count = db.query(Usuario).count()
    response = client.get(f"/api/v1/usuarios/{payload}", headers=auth_headers)
    assert response.status_code == 404
    _assert_no_internal_details(response)
    _assert_users_unchanged(db, count)


@pytest.mark.parametrize("payload", PAYLOADS)
def test_order_status_filter_treats_sql_payload_as_literal(
    client, db, auth_headers, payload
):
    count = db.query(Usuario).count()
    response = client.get(
        "/api/v1/pedidos/", params={"estado": payload}, headers=auth_headers
    )
    assert response.status_code == 200
    assert all(order["estado"] == payload for order in response.json())
    _assert_no_internal_details(response)
    _assert_users_unchanged(db, count)


def test_username_with_apostrophe_does_not_cause_sql_error(client, db):
    count = db.query(Usuario).count()
    response = client.post(
        "/api/v1/auth/login",
        json={"username": "O'Reilly", "password": "Literal1!"},
    )
    assert response.status_code == 401
    _assert_no_internal_details(response)
    _assert_users_unchanged(db, count)


def test_union_payload_does_not_return_additional_users(client, db, auth_headers):
    count = db.query(Usuario).count()
    response = client.get(
        f"/api/v1/usuarios/{PAYLOADS[3]}", headers=auth_headers
    )
    assert response.status_code == 404
    assert response.json() == {"detail": "Usuario no encontrado."}
    _assert_users_unchanged(db, count)


def test_drop_table_payload_leaves_users_table_and_roles_intact(client, db):
    user_count = db.query(Usuario).count()
    role_count = db.query(UsuarioRol).count()
    response = client.post(
        "/api/v1/auth/login",
        json={"username": PAYLOADS[2], "password": "Literal1!"},
    )
    assert response.status_code == 401
    _assert_users_unchanged(db, user_count)
    assert db.query(UsuarioRol).count() == role_count


def test_injection_cannot_elevate_roles(client, db):
    role_count = db.query(UsuarioRol).count()
    response = client.post(
        "/api/v1/auth/login",
        json={"username": PAYLOADS[0], "password": "admin123"},
    )
    assert response.status_code == 401
    assert db.query(UsuarioRol).count() == role_count


def test_injection_cannot_read_another_users_order(client, db, client_auth_headers):
    order = Pedido(
        id_usuario=fixture_id("usuario-test-001"),
        estado="borrador",
        subtotal=0,
        descuento=0,
        total=0,
        cantidad_total=0,
        porcentaje_descuento_aplicado=0,
    )
    db.add(order)
    db.flush()
    response = client.get(
        f"/api/v1/pedidos/{order.id_pedido}", headers=client_auth_headers
    )
    assert response.status_code == 403
    assert "admin_test" not in response.text
    _assert_no_internal_details(response)


def test_injection_cannot_open_global_sales_as_partner(client, client_auth_headers):
    response = client.get(
        "/api/v1/ventas/",
        params={"username": PAYLOADS[0]},
        headers=client_auth_headers,
    )
    assert response.status_code == 403
    assert "access_token" not in response.text
    _assert_no_internal_details(response)


def test_sql_injection_suite_uses_only_isolated_test_database(db):
    if POSTGRES_TEST_URL:
        assert db.bind.dialect.name == "postgresql"
        assert db.bind.engine.url.database == "amazonfish_portfolio_test"
    else:
        assert db.bind.dialect.name == "sqlite"
        assert "test_amazonfish.db" in str(db.bind.engine.url)
