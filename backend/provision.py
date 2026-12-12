"""Provision an administrator in a local database without a default password."""
import argparse
from getpass import getpass

from sqlalchemy import or_

from database import Base, SessionLocal, engine
from models import Persona, Rol, Usuario, UsuarioRol
from schemas import validate_password_strength
from security import get_password_hash


def provision(db, username, email, identification, password):
    validate_password_strength(password)
    if not username.strip() or not email.strip() or not identification.strip():
        raise ValueError("Username, email and identification are required.")
    if db.query(Usuario).filter_by(username=username).first() or db.query(Persona).filter(
        or_(Persona.correo == email, Persona.identificacion == identification)
    ).first():
        raise ValueError("The account or profile is already registered.")

    admin = db.query(Rol).filter_by(nombre="administrador").first()
    if admin is None:
        admin = Rol(nombre="administrador", descripcion="Administración local")
        db.add(admin)
    elif not admin.estado:
        raise ValueError("The administrator role is disabled.")

    person = Persona(nombres="Local", apellidos="Administrator", identificacion=identification, correo=email)
    db.add(person)
    db.flush()
    user = Usuario(id_persona=person.id_persona, username=username, password_hash=get_password_hash(password))
    db.add(user)
    db.flush()
    db.add(UsuarioRol(id_usuario=user.id_usuario, id_rol=admin.id_rol))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("username")
    parser.add_argument("email")
    parser.add_argument("identification")
    args = parser.parse_args()
    if engine.dialect.name != "sqlite" and (engine.dialect.name != "postgresql" or engine.url.host not in {"127.0.0.1", "::1"}):
        parser.error("Provisioning requires a local SQLite or loopback PostgreSQL database.")
    password = getpass("New password: ")
    if password != getpass("Confirm password: "):
        parser.error("Passwords do not match.")
    try:
        Base.metadata.create_all(bind=engine)
        with SessionLocal.begin() as db:
            provision(db, args.username, args.email, args.identification, password)
    except ValueError as error:
        parser.error(str(error))
    print("Administrator provisioned.")


if __name__ == "__main__":
    main()
