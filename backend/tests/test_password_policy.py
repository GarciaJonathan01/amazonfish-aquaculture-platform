import pytest
from pydantic import ValidationError

from models import Persona, Usuario
from schemas import UsuarioUpdate, validate_password_strength
from security import get_password_hash, verify_password


@pytest.mark.parametrize("password", ["Amazon1!", "clave(2026)", "1234567*"])
def test_valid_password_examples(password):
    assert validate_password_strength(password) == password


def test_seven_characters_are_rejected():
    with pytest.raises(ValueError, match="al menos 8 caracteres"):
        validate_password_strength("A1!bcde")


def test_eight_valid_characters_are_accepted():
    assert validate_password_strength("1234567*") == "1234567*"


def test_password_without_number_is_rejected():
    with pytest.raises(ValueError, match="al menos un número"):
        validate_password_strength("AmazonFish!")


def test_password_without_symbol_is_rejected():
    with pytest.raises(ValueError, match="al menos un carácter especial"):
        validate_password_strength("AmazonFish1")


def test_space_is_not_a_special_character():
    with pytest.raises(ValueError, match="al menos un carácter especial"):
        validate_password_strength("Amazon 1")


@pytest.mark.parametrize("password", ["!Amazon1", "Amazon1!"])
def test_symbol_at_either_end_is_accepted(password):
    assert validate_password_strength(password) == password


def test_empty_password_is_rejected():
    with pytest.raises(ValueError, match="al menos 8 caracteres"):
        validate_password_strength("")


def test_valid_value_is_returned_without_trimming():
    password = " Amazon1! "
    assert validate_password_strength(password) == password


def test_usuario_update_allows_none_and_updates_without_password():
    assert UsuarioUpdate(password=None).password is None
    update = UsuarioUpdate(username="nuevo_nombre", estado=False)
    assert update.password is None


def test_usuario_update_rejects_empty_password():
    with pytest.raises(ValidationError):
        UsuarioUpdate(password="")


def _new_person(db, suffix):
    person = Persona(
        nombres="Policy",
        apellidos="Test",
        identificacion=f"policy-{suffix}",
        correo=f"policy-{suffix}@test.local",
    )
    db.add(person)
    db.flush()
    return person


@pytest.mark.parametrize(
    ("password", "message"),
    [
        ("AmazonFish!", "al menos un número"),
        ("AmazonFish1", "al menos un carácter especial"),
    ],
)
def test_admin_create_rejects_weak_passwords(
    client, db, auth_headers, password, message
):
    person = _new_person(db, password[-1].encode().hex())
    response = client.post(
        "/api/v1/usuarios/",
        json={
            "id_persona": person.id_persona,
            "username": f"weak_{password[-1].encode().hex()}",
            "password": password,
        },
        headers=auth_headers,
    )
    assert response.status_code == 422
    assert message in response.text
    assert password not in response.text


def test_admin_create_accepts_strong_password_and_stores_only_hash(
    client, db, auth_headers
):
    password = "Admin2026!"
    person = _new_person(db, "admin-create")
    response = client.post(
        "/api/v1/usuarios/",
        json={
            "id_persona": person.id_persona,
            "username": "policy_admin_create",
            "password": password,
        },
        headers=auth_headers,
    )
    assert response.status_code == 201
    assert password not in response.text
    assert "password" not in response.json()
    assert "password_hash" not in response.json()
    user = db.query(Usuario).filter(Usuario.username == "policy_admin_create").one()
    assert user.password_hash != password
    assert verify_password(password, user.password_hash)


def test_admin_update_rejects_weak_password_without_changing_hash(
    client, db, auth_headers
):
    user = db.query(Usuario).filter(Usuario.id_usuario == "usuario-test-002").one()
    old_hash = user.password_hash
    response = client.put(
        f"/api/v1/usuarios/{user.id_usuario}",
        json={"password": "Password2026"},
        headers=auth_headers,
    )
    assert response.status_code == 422
    db.refresh(user)
    assert user.password_hash == old_hash


def test_admin_update_accepts_strong_password_and_new_hash_can_login(
    client, db, auth_headers
):
    password = "Vendor2026!"
    user = db.query(Usuario).filter(Usuario.id_usuario == "usuario-test-002").one()
    response = client.put(
        f"/api/v1/usuarios/{user.id_usuario}",
        json={"password": password},
        headers=auth_headers,
    )
    assert response.status_code == 200
    db.refresh(user)
    assert verify_password(password, user.password_hash)
    login = client.post(
        "/api/v1/auth/login",
        json={"username": "vendor_test", "password": password},
    )
    assert login.status_code == 200


def test_admin_update_without_password_keeps_hash(client, db, auth_headers):
    user = db.query(Usuario).filter(Usuario.id_usuario == "usuario-test-002").one()
    old_hash = user.password_hash
    response = client.put(
        f"/api/v1/usuarios/{user.id_usuario}",
        json={"username": "vendor_policy_renamed", "estado": True},
        headers=auth_headers,
    )
    assert response.status_code == 200
    db.refresh(user)
    assert user.username == "vendor_policy_renamed"
    assert user.password_hash == old_hash


def test_public_register_rejects_weak_password_without_echo(client):
    password = "Public2026"
    response = client.post(
        "/api/v1/auth/register",
        json={
            "nombres": "Public",
            "apellidos": "Weak",
            "identificacion": "public-weak",
            "correo": "public-weak@test.local",
            "username": "public_weak",
            "password": password,
        },
    )
    assert response.status_code == 422
    assert password not in response.text


def test_public_register_accepts_strong_password(client, db):
    password = "Public2026!"
    response = client.post(
        "/api/v1/auth/register",
        json={
            "nombres": "Public",
            "apellidos": "Strong",
            "identificacion": "public-strong",
            "correo": "public-strong@test.local",
            "username": "public_strong",
            "password": password,
        },
    )
    assert response.status_code == 201
    assert password not in response.text
    user = db.query(Usuario).filter(Usuario.username == "public_strong").one()
    assert verify_password(password, user.password_hash)


def test_recovery_rejects_weak_password_and_preserves_hash(client, db):
    user = db.query(Usuario).filter(Usuario.id_usuario == "usuario-test-003").one()
    old_hash = user.password_hash
    password = "Recovery2026"
    response = client.post(
        "/api/v1/auth/recover-password",
        json={
            "username": "client_test",
            "identificacion": "7777777777",
            "correo": "client@test.amazonfish.com",
            "new_password": password,
        },
    )
    assert response.status_code == 422
    assert password not in response.text
    db.refresh(user)
    assert user.password_hash == old_hash


def test_recovery_accepts_strong_password_and_new_hash_can_login(client, db):
    password = "Recovery2026!"
    response = client.post(
        "/api/v1/auth/recover-password",
        json={
            "username": "client_test",
            "identificacion": "7777777777",
            "correo": "client@test.amazonfish.com",
            "new_password": password,
        },
    )
    assert response.status_code == 200
    user = db.query(Usuario).filter(Usuario.id_usuario == "usuario-test-003").one()
    assert verify_password(password, user.password_hash)
    login = client.post(
        "/api/v1/auth/login",
        json={"username": "client_test", "password": password},
    )
    assert login.status_code == 200


def test_historical_weak_password_can_still_login(client):
    response = client.post(
        "/api/v1/auth/login",
        json={"username": "admin_test", "password": "admin123"},
    )
    assert response.status_code == 200
    assert "access_token" in response.json()


def test_password_hash_is_not_serialized_by_user_endpoint(
    client, db, auth_headers
):
    user = db.query(Usuario).filter(Usuario.id_usuario == "usuario-test-001").one()
    response = client.get(
        f"/api/v1/usuarios/{user.id_usuario}", headers=auth_headers
    )
    assert response.status_code == 200
    body = response.json()
    assert "password" not in body
    assert "password_hash" not in body
    assert user.password_hash not in response.text


def test_existing_hash_algorithm_remains_compatible():
    password = "Compatible1!"
    password_hash = get_password_hash(password)
    assert password_hash.startswith("$2")
    assert verify_password(password, password_hash)
