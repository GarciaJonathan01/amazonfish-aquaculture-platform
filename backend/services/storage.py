import os
import httpx
from urllib.parse import urlparse
from dataclasses import dataclass
import logging

logger = logging.getLogger(__name__)

class StorageError(Exception): pass
class StorageConfigurationError(StorageError): pass
class StorageOperationError(StorageError): pass
class InvalidStoragePathError(StorageError): pass

@dataclass(frozen=True)
class StorageConfig:
    base_url: str
    api_key: str
    authorization: str | None
    bucket: str

def load_storage_config() -> StorageConfig:
    url = os.getenv("SUPABASE_URL")
    if not url:
        raise StorageConfigurationError("Falta configurar SUPABASE_URL.")

    url = url.rstrip('/')
    parsed = urlparse(url)
    if parsed.scheme != "https":
        raise StorageConfigurationError("Esquema SUPABASE_URL debe ser https.")
    if not parsed.netloc:
        raise StorageConfigurationError("Dominio SUPABASE_URL no presente.")
    if parsed.username or parsed.password:
        raise StorageConfigurationError("Credenciales en SUPABASE_URL no permitidas.")
    if parsed.query or parsed.fragment:
        raise StorageConfigurationError("Query/Fragment en SUPABASE_URL no permitidos.")
    if parsed.path and parsed.path != "/":
        raise StorageConfigurationError("Rutas adicionales en SUPABASE_URL no permitidas.")

    secret_key = os.getenv("SUPABASE_SECRET_KEY")
    service_role_key = os.getenv("SUPABASE_SERVICE_ROLE_KEY")

    if secret_key:
        api_key = secret_key
        auth = None
    elif service_role_key:
        api_key = service_role_key
        auth = f"Bearer {service_role_key}"
    else:
        raise StorageConfigurationError("Falta configurar claves de Supabase.")

    return StorageConfig(
        base_url=url,
        api_key=api_key,
        authorization=auth,
        bucket="productos"
    )

def validate_object_path(path: str, expected_product_id: str | None = None) -> str:
    if not path:
        raise InvalidStoragePathError("Ruta vacía.")
    if ".." in path or "/./" in path or path.startswith("./") or "\\" in path or "//" in path:
        raise InvalidStoragePathError("Formato de ruta inválido.")
    if "%" in path:
        raise InvalidStoragePathError("Caracteres escapados no permitidos.")

    parts = path.split("/")
    if len(parts) != 2:
        raise InvalidStoragePathError("Estructura de ruta debe tener exactamente dos segmentos.")

    id_prod, archivo = parts
    if not id_prod or not archivo:
        raise InvalidStoragePathError("Segmentos vacíos no permitidos.")

    if expected_product_id and id_prod != expected_product_id:
        raise InvalidStoragePathError("El id_producto no coincide con el esperado.")

    if not archivo.endswith(".webp"):
        raise InvalidStoragePathError("La extensión debe ser .webp.")

    uuid_hex = archivo[:-5]
    if len(uuid_hex) != 32 or not all(c in "0123456789abcdefABCDEF" for c in uuid_hex):
        raise InvalidStoragePathError("Formato de UUID en archivo inválido.")

    return path

def build_object_path(id_producto: str) -> str:
    import uuid
    path = f"{id_producto}/{uuid.uuid4().hex}.webp"
    return validate_object_path(path)

def build_public_url(config: StorageConfig, object_path: str) -> str:
    return f"{config.base_url}/storage/v1/object/public/{config.bucket}/{object_path}"

def extract_object_path(config: StorageConfig, public_url: str, expected_product_id: str) -> str:
    parsed_url = urlparse(public_url)
    parsed_base = urlparse(config.base_url)

    if parsed_url.scheme != parsed_base.scheme or parsed_url.netloc != parsed_base.netloc:
        raise InvalidStoragePathError("Dominio o esquema no autorizado.")
    if parsed_url.query or parsed_url.fragment:
        raise InvalidStoragePathError("URL con query o fragment no permitida.")

    path_prefix = f"/storage/v1/object/public/{config.bucket}/"
    if not parsed_url.path.startswith(path_prefix):
        raise InvalidStoragePathError("Ruta no pertenece al bucket esperado.")

    object_path = parsed_url.path[len(path_prefix):]
    return validate_object_path(object_path, expected_product_id)

def _get_headers(config: StorageConfig) -> dict:
    headers = {"apikey": config.api_key}
    if config.authorization:
        headers["Authorization"] = config.authorization
    return headers

async def upload_object(config: StorageConfig, object_path: str, content: bytes) -> str:
    validate_object_path(object_path)

    headers = _get_headers(config)
    headers["Content-Type"] = "image/webp"

    api_url = f"{config.base_url}/storage/v1/object/{config.bucket}/{object_path}"

    try:
        async with httpx.AsyncClient(timeout=15.0) as client:
            response = await client.post(api_url, content=content, headers=headers)
            if response.status_code not in (200, 201):
                raise StorageOperationError("Error del proveedor al subir la imagen.")
    except (httpx.TimeoutException, httpx.RequestError):
        raise StorageOperationError("Error de red al subir la imagen.")

    return build_public_url(config, object_path)

async def delete_object(config: StorageConfig, object_path: str) -> None:
    validate_object_path(object_path)

    headers = _get_headers(config)
    api_url = f"{config.base_url}/storage/v1/object/{config.bucket}/{object_path}"

    try:
        async with httpx.AsyncClient(timeout=15.0) as client:
            response = await client.delete(api_url, headers=headers)
            if response.status_code not in (200, 204):
                raise StorageOperationError("Error del proveedor al eliminar la imagen.")
    except (httpx.TimeoutException, httpx.RequestError):
        raise StorageOperationError("Error de red al eliminar la imagen.")
