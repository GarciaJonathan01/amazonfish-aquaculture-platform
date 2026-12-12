"""
AmazonFish Backend – Aplicación Principal FastAPI
Sistema de Gestión Acuícola | GR09 | Construcción y Evolución de Software
"""
import os
from urllib.parse import urlsplit

from fastapi import FastAPI
from fastapi.exceptions import RequestValidationError
from fastapi.middleware.cors import CORSMiddleware
from fastapi.responses import JSONResponse

from database import engine, Base
from routers import auth, personas, usuarios, roles, proveedores, productos_acuicola, pedidos, ventas, configuracion
import version

# Crea las tablas en la base de datos al iniciar (útil para SQLite en tests)
Base.metadata.create_all(bind=engine)

# Inicialización segura para tests/SQLite de la configuración singleton
from sqlalchemy.orm import Session
from models import ConfiguracionDescuentoVolumen
with Session(engine) as session:
    config = session.query(ConfiguracionDescuentoVolumen).filter_by(id_configuracion=1).first()
    if not config:
        config = ConfiguracionDescuentoVolumen(
            id_configuracion=1,
            cantidad_umbral=30,
            porcentaje_descuento=5.00,
            activo=True
        )
        session.add(config)
        session.commit()

app = FastAPI(
    title="🐟 AmazonFish API",
    description=(
        "Backend del **Sistema de Gestión Acuícola AmazonFish** – GR09\n\n"
        "Módulos: Personas, Usuarios, Roles, Proveedores, Productos Acuícolas, Pedidos, Ventas.\n\n"
        "**Universidad de las Fuerzas Armadas ESPE** | Construcción y Evolución de Software | NRC 30743"
    ),
    version=version.VERSION,
    docs_url="/api/docs",
    redoc_url="/api/redoc",
    openapi_url="/api/openapi.json",
)


@app.exception_handler(RequestValidationError)
async def validation_exception_handler(_, exc: RequestValidationError):
    """Evita reflejar contraseñas en errores 422 sin alterar otros campos."""
    sanitized_errors = []
    for error in exc.errors():
        sanitized = dict(error)
        location = sanitized.get("loc", ())
        if any(part in {"password", "new_password"} for part in location):
            sanitized.pop("input", None)
            sanitized.pop("ctx", None)
        sanitized_errors.append(sanitized)
    return JSONResponse(status_code=422, content={"detail": sanitized_errors})

# ── CORS ──────────────────────────────────────────────────────────
cors_origins = [origin.strip() for origin in os.getenv("CORS_ORIGINS", "").split(",") if origin.strip()]
for origin in cors_origins:
    parsed = urlsplit(origin)
    if (parsed.scheme not in {"http", "https"} or not parsed.hostname or parsed.username is not None
            or parsed.path or parsed.query or parsed.fragment or "*" in origin):
        raise RuntimeError("CORS_ORIGINS must contain only explicit HTTP(S) origins.")
app.add_middleware(
    CORSMiddleware,
    allow_origins=cors_origins,
    allow_credentials=False,
    allow_methods=["GET", "POST", "PUT", "PATCH", "DELETE", "OPTIONS"],
    allow_headers=["Authorization", "Content-Type"],
)

# ── Routers ───────────────────────────────────────────────────────
app.include_router(auth.router,              prefix="/api/v1/auth",       tags=["🔐 Autenticación"])
app.include_router(personas.router,          prefix="/api/v1/personas",   tags=["👤 Personas"])
app.include_router(usuarios.router,          prefix="/api/v1/usuarios",   tags=["🧑‍💻 Usuarios"])
app.include_router(roles.router,             prefix="/api/v1/roles",      tags=["🛡️ Roles"])
app.include_router(proveedores.router,       prefix="/api/v1/proveedores",tags=["🚚 Proveedores"])
app.include_router(productos_acuicola.router,prefix="/api/v1/productos",  tags=["🐠 Productos Acuícolas"])
app.include_router(pedidos.router,            prefix="/api/v1/pedidos",    tags=["🛒 Pedidos"])
app.include_router(ventas.router,             prefix="/api/v1/ventas",     tags=["💵 Ventas"])
app.include_router(configuracion.router,      prefix="/api/v1/configuracion", tags=["⚙️ Configuración"])


# ── Endpoints de salud ────────────────────────────────────────────

@app.get("/", tags=["❤️ Health"])
def root():
    """Información general del servicio."""
    return {
        "sistema": "AmazonFish API",
        "version": version.VERSION,
        "build_date": version.BUILD_DATE,
        "grupo": "GR09",
        "nrc": "30743",
        "estado": "operativo",
        "docs": "/api/docs",
    }


@app.get("/health", tags=["❤️ Health"])
def health_check():
    """Local health check."""
    return {"status": "healthy", "service": "amazonfish-backend"}
