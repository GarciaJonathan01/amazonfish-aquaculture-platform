"""
AmazonFish – Test Fixtures (conftest.py)
Configura una base de datos SQLite en memoria para tests,
sin necesidad de conexión a Supabase en CI/CD.
"""
import os
import secrets
import uuid
from pathlib import Path
from tempfile import TemporaryDirectory
from functools import lru_cache

os.environ["SECRET_KEY"] = secrets.token_hex(32)
os.environ["DATABASE_URL"] = "sqlite:///:memory:"
os.environ["CORS_ORIGINS"] = "http://localhost:3000"

import pytest
from fastapi.testclient import TestClient
from sqlalchemy import create_engine
from sqlalchemy.engine import make_url
from sqlalchemy.orm import sessionmaker

from database import Base, get_db
from main import app
from models import Rol, Persona, Usuario, UsuarioRol, ConfiguracionDescuentoVolumen
from security import get_password_hash

# ── Base de datos SQLite para tests ──────────────────────────────
POSTGRES_TEST_URL = os.environ.get("AMAZONFISH_TEST_POSTGRES_URL")
if POSTGRES_TEST_URL:
    url = make_url(POSTGRES_TEST_URL)
    if (url.drivername not in {"postgresql", "postgresql+psycopg2"} or url.host != "127.0.0.1"
            or url.username != "portfolio_test" or url.database != "amazonfish_portfolio_test"
            or url.query):
        raise ValueError("Use the isolated AmazonFish test database on IPv4 loopback.")
    engine_test = create_engine(url)
else:
    test_directory = TemporaryDirectory(prefix="amazonfish-tests-")
    url = f"sqlite:///{(Path(test_directory.name) / 'test_amazonfish.db').as_posix()}"
    engine_test = create_engine(url, connect_args={"check_same_thread": False})


def fixture_id(label: str) -> str:
    return str(uuid.uuid5(uuid.NAMESPACE_URL, f"urn:amazonfish:test:{label}")) if POSTGRES_TEST_URL else label


TestingSession = sessionmaker(autocommit=False, autoflush=False, bind=engine_test)


@lru_cache
def _fixture_password(plain):
    return get_password_hash(plain)


def _seed(db) -> None:
    """Inserta datos iniciales de prueba."""
    # Roles
    for nombre, desc in [
        ("administrador", "Control total"),
        ("vendedor", "Ventas y pedidos"),
        ("socio", "Cliente del negocio"),
    ]:
        if not db.query(Rol).filter(Rol.id_rol == fixture_id(f"rol-{nombre[:5]}-001")).first():
            db.add(Rol(id_rol=fixture_id(f"rol-{nombre[:5]}-001"), nombre=nombre, descripcion=desc))

    # Persona de prueba 1 (Admin)
    if not db.query(Persona).filter(Persona.id_persona == fixture_id("persona-test-001")).first():
        db.add(Persona(
            id_persona=fixture_id("persona-test-001"),
            nombres="Admin",
            apellidos="Test",
            identificacion="9999999999",
            correo="admin@test.amazonfish.com",
        ))

    # Persona de prueba 2 (Vendor)
    if not db.query(Persona).filter(Persona.id_persona == fixture_id("persona-test-002")).first():
        db.add(Persona(
            id_persona=fixture_id("persona-test-002"),
            nombres="Vendor",
            apellidos="Test",
            identificacion="8888888888",
            correo="vendor@test.amazonfish.com",
        ))

    # Persona de prueba 3 (Client)
    if not db.query(Persona).filter(Persona.id_persona == fixture_id("persona-test-003")).first():
        db.add(Persona(
            id_persona=fixture_id("persona-test-003"),
            nombres="Client",
            apellidos="Test",
            identificacion="7777777777",
            correo="client@test.amazonfish.com",
        ))

    # Usuario de prueba (contraseña: admin123)
    if not db.query(Usuario).filter(Usuario.id_usuario == fixture_id("usuario-test-001")).first():
        db.add(Usuario(
            id_usuario=fixture_id("usuario-test-001"),
            id_persona=fixture_id("persona-test-001"),
            username="admin_test",
            password_hash=_fixture_password("admin123"),
        ))

    # Asignar rol administrador
    if not db.query(UsuarioRol).filter(UsuarioRol.id_usuario_rol == fixture_id("ur-test-001")).first():
        db.add(UsuarioRol(
            id_usuario_rol=fixture_id("ur-test-001"),
            id_usuario=fixture_id("usuario-test-001"),
            id_rol=fixture_id("rol-admin-001"),
        ))

    # Usuario vendedor
    if not db.query(Usuario).filter(Usuario.id_usuario == fixture_id("usuario-test-002")).first():
        db.add(Usuario(
            id_usuario=fixture_id("usuario-test-002"),
            id_persona=fixture_id("persona-test-002"),
            username="vendor_test",
            password_hash=_fixture_password("vendor123"),
        ))
    if not db.query(UsuarioRol).filter(UsuarioRol.id_usuario_rol == fixture_id("ur-test-002")).first():
        db.add(UsuarioRol(
            id_usuario_rol=fixture_id("ur-test-002"),
            id_usuario=fixture_id("usuario-test-002"),
            id_rol=fixture_id("rol-vende-001"),
        ))

    # Usuario socio
    if not db.query(Usuario).filter(Usuario.id_usuario == fixture_id("usuario-test-003")).first():
        db.add(Usuario(
            id_usuario=fixture_id("usuario-test-003"),
            id_persona=fixture_id("persona-test-003"),
            username="client_test",
            password_hash=_fixture_password("client123"),
        ))
    if not db.query(UsuarioRol).filter(UsuarioRol.id_usuario_rol == fixture_id("ur-test-003")).first():
        db.add(UsuarioRol(
            id_usuario_rol=fixture_id("ur-test-003"),
            id_usuario=fixture_id("usuario-test-003"),
            id_rol=fixture_id("rol-socio-001"),
        ))

    # Singleton de configuración
    if not db.query(ConfiguracionDescuentoVolumen).filter_by(id_configuracion=1).first():
        db.add(ConfiguracionDescuentoVolumen(
            id_configuracion=1,
            cantidad_umbral=30,
            porcentaje_descuento=5.00,
            activo=True
        ))

    db.commit()


@pytest.fixture(scope="session", autouse=True)
def setup_database():
    """Crea las tablas antes de los tests y las elimina al finalizar."""
    Base.metadata.create_all(bind=engine_test)
    yield
    Base.metadata.drop_all(bind=engine_test)
    engine_test.dispose()


@pytest.fixture(scope="function")
def db(setup_database):
    """Provee una sesión de base de datos con rollback automático por test."""
    connection = engine_test.connect()
    transaction = connection.begin()
    session = TestingSession(bind=connection)
    _seed(session)
    yield session
    session.close()
    transaction.rollback()
    connection.close()


@pytest.fixture(scope="function")
def client(db):
    """Cliente HTTP de FastAPI con DB de test inyectada."""
    app.dependency_overrides[get_db] = lambda: db
    with TestClient(app) as c:
        yield c
    app.dependency_overrides.clear()


@pytest.fixture(scope="function")
def auth_headers(client) -> dict:
    """Headers de autenticación para el usuario admin de prueba."""
    resp = client.post("/api/v1/auth/login", json={
        "username": "admin_test",
        "password": "admin123",
    })
    assert resp.status_code == 200, f"Login failed: {resp.text}"
    return {"Authorization": f"Bearer {resp.json()['access_token']}"}

@pytest.fixture(scope="function")
def vendor_auth_headers(client) -> dict:
    resp = client.post("/api/v1/auth/login", json={
        "username": "vendor_test",
        "password": "vendor123",
    })
    assert resp.status_code == 200, f"Login failed: {resp.text}"
    return {"Authorization": f"Bearer {resp.json()['access_token']}"}

@pytest.fixture(scope="function")
def client_auth_headers(client) -> dict:
    resp = client.post("/api/v1/auth/login", json={
        "username": "client_test",
        "password": "client123",
    })
    assert resp.status_code == 200, f"Login failed: {resp.text}"
    return {"Authorization": f"Bearer {resp.json()['access_token']}"}
