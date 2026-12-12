import pytest
import io
import os
import uuid
import httpx
import warnings
from datetime import datetime
from PIL import Image
from unittest.mock import patch, AsyncMock, PropertyMock
from fastapi.testclient import TestClient

pytestmark = pytest.mark.anyio

from main import app
from models import ProductoAcuicola
from database import get_db

from services.image_processing import (
    sanitize_product_image,
    EmptyImageError, ImageTooLargeError, InvalidImageError, AnimatedImageError
)
from services.storage import (
    load_storage_config, StorageConfig, validate_object_path, build_object_path,
    build_public_url, extract_object_path, upload_object, delete_object,
    StorageConfigurationError, StorageOperationError, InvalidStoragePathError
)

client = TestClient(app)

def mock_get_current_user_admin():
    return {"id_usuario": "user1", "roles": ["administrador"]}

def mock_get_current_user_socio():
    return {"id_usuario": "user2", "roles": ["socio"]}

@pytest.fixture(autouse=True)
def setup_overrides():
    from security import get_current_user
    app.dependency_overrides[get_current_user] = mock_get_current_user_admin

@pytest.fixture
def db_session_mock():
    class MockDB:
        def __init__(self):
            self.should_fail_commit = False
            self.should_fail_refresh = False
            self.return_none = False
            self.p = ProductoAcuicola(
                id_producto="test-id",
                codigo_producto="P-1",
                nombre="Test",
                descripcion="Desc",
                precio_unitario=10.0,
                stock_actual=100.0,
                stock_minimo=10.0,
                unidad_medida="kg",
                estado=True,
                tipo_producto="balanceado",
                fecha_registro=datetime.utcnow(),
                imagen_url="https://tu-proyecto.example.invalid/storage/v1/object/public/productos/test-id/1234567890abcdef1234567890abcdef.webp"
            )

        def query(self, *args):
            class Q:
                def filter(self_, *a):
                    return self_
                def first(self_):
                    return None if self.return_none else self.p
            return Q()

        def commit(self):
            if self.should_fail_commit:
                raise Exception("DB Error")

        def rollback(self):
            pass

        def refresh(self, obj):
            if self.should_fail_refresh:
                raise Exception("Refresh Error")

    return MockDB()

def generate_test_image(format="JPEG", size=(100, 100), corrupt=False, mode="RGB"):
    if corrupt:
        return b"not an image data string here"

    color = "red"
    if mode == "RGBA":
        color = (255, 0, 0, 128)

    img = Image.new(mode, size, color=color)
    buf = io.BytesIO()
    img.save(buf, format=format)
    return buf.getvalue()

# ==================================================
# PRUEBAS DE IMAGE PROCESSING
# ==================================================

def test_image_processing_empty():
    with pytest.raises(EmptyImageError):
        sanitize_product_image(b"")

def test_image_processing_too_large():
    with pytest.raises(ImageTooLargeError):
        sanitize_product_image(b"0" * ((5 * 1024 * 1024) + 1))

def test_image_processing_valid_jpeg():
    data = generate_test_image("JPEG")
    res = sanitize_product_image(data)
    assert res.startswith(b"RIFF")
    assert b"WEBP" in res

def test_image_processing_valid_png():
    data = generate_test_image("PNG")
    res = sanitize_product_image(data)
    assert b"WEBP" in res

def test_image_processing_valid_webp():
    data = generate_test_image("WEBP")
    res = sanitize_product_image(data)
    assert b"WEBP" in res

def test_image_processing_invalid_content():
    with pytest.raises(InvalidImageError):
        sanitize_product_image(b"fake data image")

def test_image_processing_animated():
    # Creamos un WEBP animado
    img1 = Image.new("RGB", (10, 10), color="red")
    img2 = Image.new("RGB", (10, 10), color="blue")
    buf = io.BytesIO()
    img1.save(buf, format="WEBP", save_all=True, append_images=[img2])
    with pytest.raises(AnimatedImageError):
        sanitize_product_image(buf.getvalue())

def test_image_processing_too_many_pixels():
    img = Image.new("RGB", (10, 10), color="red")
    buf = io.BytesIO()
    img.save(buf, format="JPEG")

    with patch("PIL.Image.Image.size", new_callable=PropertyMock) as mock_size:
        mock_size.return_value = (4001, 4001)
        with pytest.raises(InvalidImageError):
            sanitize_product_image(buf.getvalue())

def test_image_processing_resize_dimension():
    # Una imagen de 5000x10 que no excede megapíxeles (50,000 px) pero sí la dimensión máxima (4096)
    img = Image.new("RGB", (5000, 10), color="red")
    buf = io.BytesIO()
    img.save(buf, format="JPEG")
    res = sanitize_product_image(buf.getvalue())
    with Image.open(io.BytesIO(res)) as i:
        assert i.size[0] <= 4096

def test_image_processing_transparency():
    data = generate_test_image("PNG", mode="RGBA")
    res = sanitize_product_image(data)
    with Image.open(io.BytesIO(res)) as i:
        assert i.mode == "RGBA"

def test_image_processing_warnings_no_globales():
    # Solo verificamos que DecompressionBombWarning no esté puesto globalmente
    is_error = False
    for f in warnings.filters:
        if len(f) >= 3 and f[0] == "error" and type(f[2]) is type and issubclass(f[2], Image.DecompressionBombWarning):
            is_error = True
    assert not is_error, "DecompressionBombWarning set globally"

def test_image_processing_output_too_large():
    data = generate_test_image("JPEG")
    def mock_save(self, fp, format=None, *args, **kwargs):
        fp.write(b"x" * ((5 * 1024 * 1024) + 1))
    with patch("PIL.Image.Image.save", autospec=True, side_effect=mock_save):
        with pytest.raises(ImageTooLargeError):
            sanitize_product_image(data)

def test_image_processing_truncated():
    # Simulamos una imagen truncada que pasa el open pero falla al hacer load() o verify()
    data = generate_test_image("JPEG")
    data = data[:100]  # truncate
    with pytest.raises(InvalidImageError):
        sanitize_product_image(data)

# ==================================================
# PRUEBAS DE STORAGE
# ==================================================

@patch.dict(os.environ, {"SUPABASE_URL": "https://test.example.invalid", "SUPABASE_SECRET_KEY": "secret", "SUPABASE_SERVICE_ROLE_KEY": ""}, clear=True)
def test_storage_config_secret():
    config = load_storage_config()
    assert config.api_key == "secret"
    assert config.authorization is None

@patch.dict(os.environ, {"SUPABASE_URL": "https://test.example.invalid", "SUPABASE_SECRET_KEY": "", "SUPABASE_SERVICE_ROLE_KEY": "role"}, clear=True)
def test_storage_config_legacy():
    config = load_storage_config()
    assert config.api_key == "role"
    assert config.authorization == "Bearer role"

@patch.dict(os.environ, {}, clear=True)
def test_storage_config_missing():
    with pytest.raises(StorageConfigurationError):
        load_storage_config()

@patch.dict(os.environ, {"SUPABASE_URL": "http://test.co", "SUPABASE_SECRET_KEY": "s"}, clear=True)
def test_storage_config_invalid_url():
    with pytest.raises(StorageConfigurationError, match="Esquema"):
        load_storage_config()

@patch.dict(os.environ, {"SUPABASE_URL": "https://test.co?q=1", "SUPABASE_SECRET_KEY": "s"}, clear=True)
def test_storage_config_url_query():
    with pytest.raises(StorageConfigurationError, match="Query"):
        load_storage_config()

def test_storage_validate_path():
    p = f"prod123/1234567890abcdef1234567890abcdef.webp"
    assert validate_object_path(p, "prod123") == p

    with pytest.raises(InvalidStoragePathError, match=".."):
        validate_object_path("prod/../hash.webp")

    with pytest.raises(InvalidStoragePathError, match="UUID"):
        validate_object_path("prod/invalid.webp")

    with pytest.raises(InvalidStoragePathError, match="id_producto"):
        validate_object_path(p, "otro-prod")

    with pytest.raises(InvalidStoragePathError, match="extensión"):
        validate_object_path(f"prod/{uuid.uuid4().hex}.jpg")

def test_storage_extract_path():
    c = StorageConfig("https://t.co", "k", None, "productos")
    url = f"https://t.co/storage/v1/object/public/productos/prod123/1234567890abcdef1234567890abcdef.webp"
    assert extract_object_path(c, url, "prod123") == "prod123/1234567890abcdef1234567890abcdef.webp"

    with pytest.raises(InvalidStoragePathError, match="Dominio"):
        extract_object_path(c, url.replace("t.co", "x.co"), "prod123")

    with pytest.raises(InvalidStoragePathError, match="bucket"):
        extract_object_path(c, url.replace("productos", "otros"), "prod123")

    with pytest.raises(InvalidStoragePathError, match="query"):
        extract_object_path(c, url + "?q=1", "prod123")

@patch("httpx.AsyncClient.post", new_callable=AsyncMock)
async def test_storage_upload_timeout(mock_post):
    mock_post.side_effect = httpx.TimeoutException("timeout")
    c = StorageConfig("https://t.co", "k", None, "productos")
    with pytest.raises(StorageOperationError, match="red"):
        await upload_object(c, f"p/1234567890abcdef1234567890abcdef.webp", b"data")

@patch("httpx.AsyncClient.post", new_callable=AsyncMock)
async def test_storage_upload_invalid_response(mock_post):
    mock_post.return_value.status_code = 500
    c = StorageConfig("https://t.co", "k", None, "productos")
    with pytest.raises(StorageOperationError, match="proveedor"):
        await upload_object(c, f"p/1234567890abcdef1234567890abcdef.webp", b"data")

@patch("httpx.AsyncClient.delete", new_callable=AsyncMock)
async def test_storage_delete_timeout(mock_delete):
    mock_delete.side_effect = httpx.RequestError("error")
    c = StorageConfig("https://t.co", "k", None, "productos")
    with pytest.raises(StorageOperationError, match="red"):
        await delete_object(c, f"p/1234567890abcdef1234567890abcdef.webp")

@patch("httpx.AsyncClient.delete", new_callable=AsyncMock)
async def test_storage_delete_invalid_response(mock_delete):
    mock_delete.return_value.status_code = 404
    c = StorageConfig("https://t.co", "k", None, "productos")
    with pytest.raises(StorageOperationError, match="proveedor"):
        await delete_object(c, f"p/1234567890abcdef1234567890abcdef.webp")

# ==================================================
# PRUEBAS DEL ENDPOINT
# ==================================================

@patch("routers.productos_acuicola.upload_object", new_callable=AsyncMock)
@patch("routers.productos_acuicola.delete_object", new_callable=AsyncMock)
@patch("routers.productos_acuicola.load_storage_config")
def test_endpoint_admin_exitoso(mock_load, mock_delete, mock_upload, db_session_mock):
    app.dependency_overrides[get_db] = lambda: db_session_mock
    mock_load.return_value = StorageConfig("https://tu-proyecto.example.invalid", "k", None, "productos")
    mock_upload.return_value = "https://tu-proyecto.example.invalid/storage/v1/object/public/productos/test-id/1234567890abcdef1234567890abcdef.webp"

    img_data = generate_test_image("JPEG")
    files = {"archivo": ("test.jpg", img_data, "image/jpeg")}

    response = client.post("/api/v1/productos/test-id/imagen", files=files)
    assert response.status_code == 200
    assert response.json()["imagen_url"] == mock_upload.return_value
    mock_delete.assert_called_once() # eliminó la vieja

def test_endpoint_401(db_session_mock):
    from security import get_current_user
    app.dependency_overrides.pop(get_current_user, None)
    app.dependency_overrides[get_db] = lambda: db_session_mock
    files = {"archivo": ("t.jpg", b"1", "image/jpeg")}
    r = client.post("/api/v1/productos/test-id/imagen", files=files)
    assert r.status_code == 401

def test_endpoint_403(db_session_mock):
    from security import get_current_user
    app.dependency_overrides[get_current_user] = mock_get_current_user_socio
    app.dependency_overrides[get_db] = lambda: db_session_mock
    files = {"archivo": ("t.jpg", b"1", "image/jpeg")}
    r = client.post("/api/v1/productos/test-id/imagen", files=files)
    assert r.status_code == 403

def test_endpoint_404(db_session_mock):
    db_session_mock.return_none = True
    app.dependency_overrides[get_db] = lambda: db_session_mock
    files = {"archivo": ("t.jpg", generate_test_image("JPEG"), "image/jpeg")}
    r = client.post("/api/v1/productos/test-id/imagen", files=files)
    assert r.status_code == 404

def test_endpoint_archivo_vacio(db_session_mock):
    app.dependency_overrides[get_db] = lambda: db_session_mock
    files = {"archivo": ("test.jpg", b"", "image/jpeg")}
    response = client.post("/api/v1/productos/test-id/imagen", files=files)
    assert response.status_code == 400

def test_endpoint_archivo_grande(db_session_mock):
    app.dependency_overrides[get_db] = lambda: db_session_mock
    data = b"0" * ((5 * 1024 * 1024) + 10)
    files = {"archivo": ("test.jpg", data, "image/jpeg")}
    response = client.post("/api/v1/productos/test-id/imagen", files=files)
    assert response.status_code == 413

def test_endpoint_imagen_invalida(db_session_mock):
    app.dependency_overrides[get_db] = lambda: db_session_mock
    files = {"archivo": ("test.txt", b"Esto no es imagen", "text/plain")}
    response = client.post("/api/v1/productos/test-id/imagen", files=files)
    assert response.status_code == 415

@patch("routers.productos_acuicola.load_storage_config")
def test_endpoint_storage_config_error(mock_load, db_session_mock):
    app.dependency_overrides[get_db] = lambda: db_session_mock
    mock_load.side_effect = StorageConfigurationError("error")
    files = {"archivo": ("t.jpg", generate_test_image("JPEG"), "image/jpeg")}
    response = client.post("/api/v1/productos/test-id/imagen", files=files)
    assert response.status_code == 503

@patch("routers.productos_acuicola.upload_object", new_callable=AsyncMock)
@patch("routers.productos_acuicola.load_storage_config")
def test_endpoint_storage_upload_error(mock_load, mock_upload, db_session_mock):
    app.dependency_overrides[get_db] = lambda: db_session_mock
    mock_load.return_value = StorageConfig("https://t.co", "k", None, "productos")
    mock_upload.side_effect = StorageOperationError("error")
    files = {"archivo": ("t.jpg", generate_test_image("JPEG"), "image/jpeg")}
    response = client.post("/api/v1/productos/test-id/imagen", files=files)
    assert response.status_code == 502

@patch("routers.productos_acuicola.delete_object", new_callable=AsyncMock)
@patch("routers.productos_acuicola.upload_object", new_callable=AsyncMock)
@patch("routers.productos_acuicola.load_storage_config")
def test_endpoint_commit_falla(mock_load, mock_upload, mock_delete, db_session_mock):
    db_session_mock.should_fail_commit = True
    app.dependency_overrides[get_db] = lambda: db_session_mock
    mock_load.return_value = StorageConfig("https://t.co", "k", None, "productos")
    mock_upload.return_value = "https://new"

    files = {"archivo": ("t.jpg", generate_test_image("JPEG"), "image/jpeg")}
    response = client.post("/api/v1/productos/test-id/imagen", files=files)
    assert response.status_code == 500
    mock_delete.assert_called_once() # Limpieza compensatoria de la NUEVA ruta

@patch("routers.productos_acuicola.delete_object", new_callable=AsyncMock)
@patch("routers.productos_acuicola.upload_object", new_callable=AsyncMock)
@patch("routers.productos_acuicola.load_storage_config")
def test_endpoint_commit_y_rollback_falla(mock_load, mock_upload, mock_delete, db_session_mock):
    db_session_mock.should_fail_commit = True
    # mock rollback to fail
    def fail_rollback(): raise Exception("rollback fail")
    db_session_mock.rollback = fail_rollback
    app.dependency_overrides[get_db] = lambda: db_session_mock
    mock_load.return_value = StorageConfig("https://t.co", "k", None, "productos")
    mock_upload.return_value = "https://new"

    files = {"archivo": ("t.jpg", generate_test_image("JPEG"), "image/jpeg")}
    response = client.post("/api/v1/productos/test-id/imagen", files=files)
    assert response.status_code == 500
    # No expone error interno, devuelve 500 y de todos modos intentó borrar

@patch("routers.productos_acuicola.delete_object", new_callable=AsyncMock)
@patch("routers.productos_acuicola.upload_object", new_callable=AsyncMock)
@patch("routers.productos_acuicola.load_storage_config")
def test_endpoint_commit_falla_y_limpieza_falla(mock_load, mock_upload, mock_delete, db_session_mock):
    db_session_mock.should_fail_commit = True
    app.dependency_overrides[get_db] = lambda: db_session_mock
    mock_load.return_value = StorageConfig("https://t.co", "k", None, "productos")
    mock_upload.return_value = "https://new"
    mock_delete.side_effect = Exception("delete fail")

    files = {"archivo": ("t.jpg", generate_test_image("JPEG"), "image/jpeg")}
    response = client.post("/api/v1/productos/test-id/imagen", files=files)
    assert response.status_code == 500

@patch("routers.productos_acuicola.delete_object", new_callable=AsyncMock)
@patch("routers.productos_acuicola.upload_object", new_callable=AsyncMock)
@patch("routers.productos_acuicola.load_storage_config")
def test_endpoint_commit_exitoso_y_refresh_falla(mock_load, mock_upload, mock_delete, db_session_mock):
    db_session_mock.should_fail_refresh = True
    app.dependency_overrides[get_db] = lambda: db_session_mock
    mock_load.return_value = StorageConfig("https://t.co", "k", None, "productos")
    mock_upload.return_value = "https://new"

    files = {"archivo": ("t.jpg", generate_test_image("JPEG"), "image/jpeg")}
    response = client.post("/api/v1/productos/test-id/imagen", files=files)
    assert response.status_code == 500
    mock_delete.assert_not_called() # No debe eliminar la nueva si hizo commit

@patch("routers.productos_acuicola.delete_object", new_callable=AsyncMock)
@patch("routers.productos_acuicola.upload_object", new_callable=AsyncMock)
@patch("routers.productos_acuicola.load_storage_config")
def test_endpoint_eliminacion_anterior_falla(mock_load, mock_upload, mock_delete, db_session_mock):
    app.dependency_overrides[get_db] = lambda: db_session_mock
    mock_load.return_value = StorageConfig("https://t.co", "k", None, "productos")
    mock_upload.return_value = "https://new"
    mock_delete.side_effect = StorageOperationError("no borra")

    files = {"archivo": ("t.jpg", generate_test_image("JPEG"), "image/jpeg")}
    response = client.post("/api/v1/productos/test-id/imagen", files=files)
    assert response.status_code == 200 # Devuelve 200 aunque falle el borrado viejo

@patch("routers.productos_acuicola.delete_object", new_callable=AsyncMock)
@patch("routers.productos_acuicola.upload_object", new_callable=AsyncMock)
@patch("routers.productos_acuicola.load_storage_config")
def test_endpoint_url_anterior_invalida(mock_load, mock_upload, mock_delete, db_session_mock):
    db_session_mock.p.imagen_url = "https://malicioso/no-valido"
    app.dependency_overrides[get_db] = lambda: db_session_mock
    mock_load.return_value = StorageConfig("https://t.co", "k", None, "productos")
    mock_upload.return_value = "https://new"

    files = {"archivo": ("t.jpg", generate_test_image("JPEG"), "image/jpeg")}
    response = client.post("/api/v1/productos/test-id/imagen", files=files)
    assert response.status_code == 200
    mock_delete.assert_not_called() # No intenta eliminar ruta inválida

def test_schemas_imagen_url_no_aceptada():
    from schemas import ProductoBase, ProductoUpdate, ProductoResponse
    # "imagen_url" no debe estar en ProductoBase ni ProductoUpdate
    assert "imagen_url" not in ProductoBase.model_fields
    assert "imagen_url" not in ProductoUpdate.model_fields
    assert "imagen_url" in ProductoResponse.model_fields

    payload = ProductoUpdate.model_validate({"nombre": "x", "imagen_url": "https://malicioso.example/imagen.webp"})
    assert "imagen_url" not in payload.model_dump(exclude_none=True)
