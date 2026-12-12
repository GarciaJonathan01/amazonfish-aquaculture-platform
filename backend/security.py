"""
AmazonFish Backend – Seguridad
JWT authentication, bcrypt password hashing y control de acceso por rol.
"""
import os
from datetime import datetime, timedelta, timezone
from typing import Optional
from uuid import UUID

import jwt
from jwt import InvalidTokenError
from dotenv import load_dotenv
import bcrypt
import re

from fastapi import HTTPException, status, Depends
from fastapi.security import HTTPBearer, HTTPAuthorizationCredentials
from sqlalchemy.orm import Session
from database import get_db
from models import Rol, Usuario, UsuarioRol

load_dotenv()
SECRET_KEY = os.getenv("SECRET_KEY", "")
if not re.fullmatch(r"[0-9a-fA-F]{64}", SECRET_KEY) or len(set(SECRET_KEY.lower())) < 8:
    raise RuntimeError("SECRET_KEY must be a random 32-byte value encoded as 64 hexadecimal characters.")
ALGORITHM = "HS256"
ACCESS_TOKEN_EXPIRE_MINUTES = 30
TOKEN_ISSUER = "amazonfish"
TOKEN_AUDIENCE = "amazonfish-api"

security = HTTPBearer()


# ── Contraseñas ──────────────────────────────────────────────────

def verify_password(plain: str, hashed: str) -> bool:
    """Verifica contraseña contra su hash bcrypt."""
    encoded = plain.encode("utf-8")
    if len(encoded) > 72:
        return False
    try:
        return bcrypt.checkpw(encoded, hashed.encode("ascii"))
    except ValueError:
        return False


def get_password_hash(password: str) -> str:
    """Genera hash bcrypt de la contraseña. Nunca se almacena en texto plano."""
    return bcrypt.hashpw(password.encode("utf-8"), bcrypt.gensalt(rounds=12)).decode("ascii")


# ── JWT ──────────────────────────────────────────────────────────

def create_access_token(data: dict, expires_delta: Optional[timedelta] = None) -> str:
    """Genera un token JWT firmado."""
    to_encode = data.copy()
    expire = datetime.now(timezone.utc) + (
        timedelta(minutes=ACCESS_TOKEN_EXPIRE_MINUTES) if expires_delta is None else expires_delta
    )
    to_encode.update({"exp": expire, "iss": TOKEN_ISSUER, "aud": TOKEN_AUDIENCE})
    return jwt.encode(to_encode, SECRET_KEY, algorithm=ALGORITHM)


def decode_token(token: str) -> dict:
    """Decodifica y valida un token JWT. Lanza 401 si es inválido."""
    try:
        payload = jwt.decode(
            token,
            SECRET_KEY,
            algorithms=[ALGORITHM],
            audience=TOKEN_AUDIENCE,
            issuer=TOKEN_ISSUER,
            options={"require": ["exp", "sub", "iss", "aud"]},
        )
        if not payload["sub"] or not isinstance(payload.get("roles"), list):
            raise InvalidTokenError()
        if any(not isinstance(role, str) for role in payload["roles"]):
            raise InvalidTokenError()
        return payload
    except InvalidTokenError:
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="Token inválido o expirado. Por favor inicie sesión nuevamente.",
            headers={"WWW-Authenticate": "Bearer"},
        )


# ── Dependencias FastAPI ─────────────────────────────────────────

def get_current_user(
    credentials: HTTPAuthorizationCredentials = Depends(security),
    db: Session = Depends(get_db),
) -> dict:
    """Validate the token and resolve current identity and roles."""
    payload = decode_token(credentials.credentials)
    user_id = payload["sub"]
    if db.bind.dialect.name == "postgresql":
        try:
            user_id = str(UUID(user_id))
        except (ValueError, TypeError):
            raise HTTPException(status_code=401, detail="Token inválido.") from None

    user = db.query(Usuario).filter_by(id_usuario=user_id, estado=True).first()
    if user is None:
        raise HTTPException(status_code=401, detail="Sesión inválida.")
    roles = (
        db.query(Rol.nombre)
        .join(UsuarioRol, UsuarioRol.id_rol == Rol.id_rol)
        .filter(UsuarioRol.id_usuario == user.id_usuario, UsuarioRol.estado.is_(True), Rol.estado.is_(True))
        .all()
    )
    return {**payload, "sub": user.id_usuario, "username": user.username, "roles": [role for role, in roles]}


def require_role(required_role: str):
    """Decorator de rol: exige que el usuario tenga el rol indicado."""
    def _checker(current_user: dict = Depends(get_current_user)) -> dict:
        roles: list = current_user.get("roles", [])
        if required_role not in roles and "administrador" not in roles:
            raise HTTPException(
                status_code=status.HTTP_403_FORBIDDEN,
                detail=f"Acceso denegado. Se requiere el rol: '{required_role}'",
            )
        return current_user
    return _checker
