"""Contratos de asignación, remoción y reactivación de roles."""

from sqlalchemy import func
from sqlalchemy.exc import IntegrityError

from models import UsuarioRol


def _assign(client, headers, user_id="usuario-test-001", role_id="rol-socio-001"):
    return client.post(
        "/api/v1/roles/asignar",
        json={"id_usuario": user_id, "id_rol": role_id},
        headers=headers,
    )


def test_assign_new_role_returns_nested_contract(client, auth_headers, db):
    response = _assign(client, auth_headers)

    assert response.status_code == 201
    body = response.json()
    assert body["id_usuario"] == "usuario-test-001"
    assert body["id_rol"] == "rol-socio-001"
    assert body["estado"] is True
    assert body["rol"]["nombre"] == "socio"
    assert db.query(UsuarioRol).filter_by(
        id_usuario="usuario-test-001", id_rol="rol-socio-001"
    ).count() == 1


def test_remove_marks_assignment_inactive(client, auth_headers, db):
    assignment_id = _assign(client, auth_headers).json()["id_usuario_rol"]

    response = client.delete(
        f"/api/v1/roles/remover/{assignment_id}", headers=auth_headers
    )

    assert response.status_code == 204
    db.expire_all()
    assignment = db.query(UsuarioRol).filter_by(
        id_usuario_rol=assignment_id
    ).one()
    assert assignment.estado is False


def test_reassign_reactivates_same_row_without_growing(client, auth_headers, db):
    first = _assign(client, auth_headers).json()
    client.delete(
        f"/api/v1/roles/remover/{first['id_usuario_rol']}", headers=auth_headers
    )
    rows_before = db.query(UsuarioRol).filter_by(
        id_usuario="usuario-test-001", id_rol="rol-socio-001"
    ).count()

    response = _assign(client, auth_headers)

    assert response.status_code == 200
    assert response.json()["id_usuario_rol"] == first["id_usuario_rol"]
    assert response.json()["estado"] is True
    assert db.query(UsuarioRol).filter_by(
        id_usuario="usuario-test-001", id_rol="rol-socio-001"
    ).count() == rows_before == 1


def test_assign_active_role_is_idempotent(client, auth_headers, db):
    first = _assign(client, auth_headers)
    count_before = db.query(func.count(UsuarioRol.id_usuario_rol)).scalar()

    second = _assign(client, auth_headers)

    assert first.status_code == 201
    assert second.status_code == 200
    assert second.json()["id_usuario_rol"] == first.json()["id_usuario_rol"]
    assert db.query(func.count(UsuarioRol.id_usuario_rol)).scalar() == count_before


def test_assign_missing_user_returns_404(client, auth_headers):
    response = _assign(client, auth_headers, user_id="missing-user")
    assert response.status_code == 404
    assert response.json()["detail"] == "Usuario no encontrado."


def test_assign_missing_role_returns_404(client, auth_headers):
    response = _assign(client, auth_headers, role_id="missing-role")
    assert response.status_code == 404
    assert response.json()["detail"] == "Rol no encontrado."


def test_integrity_error_rolls_back_and_hides_sql(
    client, auth_headers, db, monkeypatch
):
    rollback_called = False
    original_rollback = db.rollback

    def fail_commit():
        raise IntegrityError(
            "INSERT INTO usuario_rol SECRET SQL", {}, Exception("constraint")
        )

    def tracked_rollback():
        nonlocal rollback_called
        rollback_called = True
        original_rollback()

    monkeypatch.setattr(db, "commit", fail_commit)
    monkeypatch.setattr(db, "rollback", tracked_rollback)

    response = _assign(client, auth_headers)

    assert response.status_code == 409
    assert rollback_called is True
    body = response.text.lower()
    assert "insert into" not in body
    assert "usuario_rol" not in body
    assert "constraint" not in body


def test_user_list_immediately_reflects_reactivated_role(
    client, auth_headers
):
    first = _assign(client, auth_headers).json()
    client.delete(
        f"/api/v1/roles/remover/{first['id_usuario_rol']}", headers=auth_headers
    )
    _assign(client, auth_headers)

    response = client.get("/api/v1/usuarios/", headers=auth_headers)

    assert response.status_code == 200
    user = next(
        item for item in response.json()
        if item["id_usuario"] == "usuario-test-001"
    )
    role = next(
        item for item in user["roles"]
        if item["id_rol"] == "rol-socio-001"
    )
    assert set(role) >= {
        "id_usuario_rol", "id_usuario", "id_rol", "estado", "rol"
    }
    assert role["estado"] is True
    assert role["rol"]["nombre"] == "socio"


def test_reassigning_one_role_does_not_change_other_roles(
    client, auth_headers, db
):
    admin_before = db.query(UsuarioRol).filter_by(
        id_usuario="usuario-test-001", id_rol="rol-admin-001"
    ).one()
    admin_id = admin_before.id_usuario_rol
    _assign(client, auth_headers)
    socio = db.query(UsuarioRol).filter_by(
        id_usuario="usuario-test-001", id_rol="rol-socio-001"
    ).one()
    client.delete(
        f"/api/v1/roles/remover/{socio.id_usuario_rol}", headers=auth_headers
    )

    _assign(client, auth_headers)

    db.expire_all()
    admin_after = db.query(UsuarioRol).filter_by(
        id_usuario="usuario-test-001", id_rol="rol-admin-001"
    ).one()
    assert admin_after.id_usuario_rol == admin_id
    assert admin_after.estado is True
