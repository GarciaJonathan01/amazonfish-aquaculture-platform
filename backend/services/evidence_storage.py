"""Almacenamiento privado de evidencias de pago en Supabase Storage."""
import re
import uuid
from dataclasses import replace

import httpx

from services.storage import (
    InvalidStoragePathError,
    StorageConfig,
    StorageOperationError,
    load_storage_config,
)

EVIDENCE_BUCKET = "evidencias-pago"
STORAGE_TIMEOUT_SECONDS = 15.0
MAX_PRIVATE_DOWNLOAD_BYTES = 5 * 1024 * 1024
_WEBP_NAME_PATTERN = re.compile(r"^[0-9a-fA-F]{32}\.webp$")


def load_evidence_storage_config() -> StorageConfig:
    """Carga las credenciales existentes apuntando al bucket privado."""
    return replace(load_storage_config(), bucket=EVIDENCE_BUCKET)


def validate_evidence_path(path: str, expected_sale_id: str | None = None) -> str:
    """Valida una ruta privada con forma ``id_venta/uuid.webp``."""
    if (
        not path
        or ".." in path
        or "\\" in path
        or "%" in path
        or "//" in path
        or "?" in path
        or "#" in path
    ):
        raise InvalidStoragePathError("Formato de ruta de evidencia inválido.")

    parts = path.split("/")
    if len(parts) != 2:
        raise InvalidStoragePathError("La ruta debe tener exactamente dos segmentos.")

    sale_id, filename = parts
    try:
        parsed_sale_id = uuid.UUID(sale_id)
    except (ValueError, AttributeError) as exc:
        raise InvalidStoragePathError("El id_venta de la ruta no es un UUID válido.") from exc
    if str(parsed_sale_id) != sale_id.lower() or not _WEBP_NAME_PATTERN.fullmatch(filename):
        raise InvalidStoragePathError("Estructura de ruta de evidencia inválida.")
    if expected_sale_id is not None and sale_id != str(expected_sale_id):
        raise InvalidStoragePathError("La evidencia no pertenece a la venta esperada.")
    return path


def build_evidence_path(id_venta: str) -> str:
    path = f"{id_venta}/{uuid.uuid4().hex}.webp"
    return validate_evidence_path(path, str(id_venta))


def _headers(config: StorageConfig, *, content_type: bool = False) -> dict[str, str]:
    headers = {"apikey": config.api_key}
    if config.authorization:
        headers["Authorization"] = config.authorization
    if content_type:
        headers["Content-Type"] = "image/webp"
    return headers


def _object_url(config: StorageConfig, object_path: str) -> str:
    return f"{config.base_url}/storage/v1/object/{config.bucket}/{object_path}"


async def upload_private_evidence(
    config: StorageConfig, object_path: str, content: bytes
) -> None:
    validate_evidence_path(object_path)
    try:
        async with httpx.AsyncClient(timeout=STORAGE_TIMEOUT_SECONDS) as client:
            response = await client.post(
                _object_url(config, object_path),
                content=content,
                headers=_headers(config, content_type=True),
            )
    except (httpx.TimeoutException, httpx.RequestError) as exc:
        raise StorageOperationError("Error de red al subir la evidencia.") from exc
    if response.status_code not in (200, 201):
        raise StorageOperationError("Error del proveedor al subir la evidencia.")


async def download_private_evidence(config: StorageConfig, object_path: str) -> bytes:
    validate_evidence_path(object_path)
    try:
        async with httpx.AsyncClient(timeout=STORAGE_TIMEOUT_SECONDS) as client:
            response = await client.get(
                _object_url(config, object_path), headers=_headers(config)
            )
    except (httpx.TimeoutException, httpx.RequestError) as exc:
        raise StorageOperationError("Error de red al descargar la evidencia.") from exc
    if response.status_code != 200:
        raise StorageOperationError("Error del proveedor al descargar la evidencia.")
    content = response.content
    if len(content) > MAX_PRIVATE_DOWNLOAD_BYTES:
        raise StorageOperationError("La evidencia descargada excede el tamaño permitido.")
    if len(content) < 12 or not content.startswith(b"RIFF") or content[8:12] != b"WEBP":
        raise StorageOperationError("El proveedor devolvió una evidencia inválida.")
    return content


async def delete_private_evidence(config: StorageConfig, object_path: str) -> None:
    validate_evidence_path(object_path)
    try:
        async with httpx.AsyncClient(timeout=STORAGE_TIMEOUT_SECONDS) as client:
            response = await client.delete(
                _object_url(config, object_path), headers=_headers(config)
            )
    except (httpx.TimeoutException, httpx.RequestError) as exc:
        raise StorageOperationError("Error de red al eliminar la evidencia.") from exc
    if response.status_code not in (200, 204):
        raise StorageOperationError("Error del proveedor al eliminar la evidencia.")
