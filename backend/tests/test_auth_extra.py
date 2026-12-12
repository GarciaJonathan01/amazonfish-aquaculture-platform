"""
AmazonFish – Tests para endpoints públicos de Auth (Registro y Recuperación de Clave)
Asegura la cobertura de las nuevas líneas en routers/auth.py
"""
import pytest
from models import Persona, Usuario, Rol

def test_registro_publico_exitoso(client, db):
    payload = {
        "nombres": "Cliente",
        "apellidos": "Nuevo",
        "identificacion": "1234567890",
        "correo": "cliente.nuevo@test.com",
        "telefono": "0999999999",
        "username": "clientenuevo",
        "password": "password123!"
    }
    resp = client.post("/api/v1/auth/register", json=payload)
    assert resp.status_code == 201
    data = resp.json()
    assert "Registro completado con éxito" in data["message"]
    
    # Verificar en DB
    usuario = db.query(Usuario).filter(Usuario.username == "clientenuevo").first();
    assert usuario is not None
    assert usuario.persona.identificacion == "1234567890"

def test_registro_publico_duplicado_persona(client, db):
    # Crear persona de prueba existente
    p = Persona(
        nombres="Existing",
        apellidos="Person",
        identificacion="1111111111",
        correo="existing@test.com"
    )
    db.add(p)
    db.commit()

    payload = {
        "nombres": "Otro",
        "apellidos": "Nombre",
        "identificacion": "1111111111", # Duplicado
        "correo": "otro@test.com",
        "username": "otrouser",
        "password": "password123!"
    }
    resp = client.post("/api/v1/auth/register", json=payload)
    assert resp.status_code == 400
    assert "Ya existe una persona registrada" in resp.json()["detail"]

def test_registro_publico_duplicado_username(client, db):
    # Crear usuario de prueba existente
    p = Persona(
        nombres="User",
        apellidos="Existing",
        identificacion="2222222222",
        correo="user.existing@test.com"
    )
    db.add(p)
    db.flush()
    u = Usuario(
        id_persona=p.id_persona,
        username="existing_user_name",
        password_hash="hash"
    )
    db.add(u)
    db.commit()

    payload = {
        "nombres": "Otro",
        "apellidos": "Nombre",
        "identificacion": "3333333333",
        "correo": "otro@test.com",
        "username": "existing_user_name", # Duplicado
        "password": "password123!"
    }
    resp = client.post("/api/v1/auth/register", json=payload)
    assert resp.status_code == 400
    assert "nombre de usuario ya está en uso" in resp.json()["detail"]

