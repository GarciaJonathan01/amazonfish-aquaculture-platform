"""Pruebas de historial propio y evidencias privadas de pago."""
import asyncio
import io
import json
import logging
from pathlib import Path
from unittest.mock import AsyncMock, Mock
from uuid import uuid4

import pytest
import httpx
from fastapi.testclient import TestClient
from PIL import Image
from sqlalchemy import create_engine
from sqlalchemy.orm import sessionmaker
from sqlalchemy.pool import StaticPool

from database import Base, get_db
from main import app
from models import DetallePedido, Pedido, ProductoAcuicola, Venta
from routers import ventas as ventas_router
from services.evidence_storage import (
    EVIDENCE_BUCKET,
    MAX_PRIVATE_DOWNLOAD_BYTES,
    build_evidence_path,
    download_private_evidence,
    validate_evidence_path,
)
from services.image_processing import MAX_INPUT_BYTES
from services.storage import InvalidStoragePathError, StorageConfig, StorageOperationError
from security import get_current_user

SIMULATED_WEBP = b"RIFF\x08\x00\x00\x00WEBPdata"


def _image(fmt="JPEG", *, animated=False):
    output = io.BytesIO()
    first = Image.new("RGB", (12, 12), "blue")
    if animated:
        second = Image.new("RGB", (12, 12), "red")
        first.save(output, format="WEBP", save_all=True, append_images=[second], duration=100)
    else:
        first.save(output, format=fmt)
    return output.getvalue()


def _order(db, owner="usuario-test-001", *, total=20.0, stock=10.0, estado="borrador"):
    product = ProductoAcuicola(
        codigo_producto=f"TEST-{uuid4().hex[:20]}",
        nombre="Producto evidencia",
        precio_unitario=total,
        stock_actual=stock,
        unidad_medida="kg",
        tipo_producto="balanceado",
    )
    db.add(product)
    db.flush()
    order = Pedido(
        id_usuario=owner,
        estado=estado,
        subtotal=total,
        descuento=0,
        total=total,
    )
    db.add(order)
    db.flush()
    db.add(DetallePedido(
        id_pedido=order.id_pedido,
        id_producto=product.id_producto,
        cantidad=1,
        precio_unitario=total,
        subtotal=total,
    ))
    db.commit()
    return order, product


def _sale(db, owner="usuario-test-003", *, evidence=True):
    order, _ = _order(db, owner=owner, estado="pagado")
    sale = Venta(id_pedido=order.id_pedido, metodo_pago="transferencia", monto_pagado=order.total)
    db.add(sale)
    db.flush()
    if evidence:
        sale.evidencia_path = build_evidence_path(sale.id_venta)
    db.commit()
    return sale


def _mock_storage(monkeypatch, *, upload_error=None, content=SIMULATED_WEBP):
    config = StorageConfig("https://test.example.invalid", "secret", None, EVIDENCE_BUCKET)
    monkeypatch.setattr(ventas_router, "load_evidence_storage_config", Mock(return_value=config))
    upload = AsyncMock(side_effect=upload_error)
    download = AsyncMock(return_value=content)
    delete = AsyncMock()
    monkeypatch.setattr(ventas_router, "upload_private_evidence", upload)
    monkeypatch.setattr(ventas_router, "download_private_evidence", download)
    monkeypatch.setattr(ventas_router, "delete_private_evidence", delete)
    return upload, download, delete


@pytest.fixture
def rollback_client():
    """Sesión aislada con commits reales para probar rollbacks del endpoint."""
    engine = create_engine(
        "sqlite://",
        connect_args={"check_same_thread": False},
        poolclass=StaticPool,
    )
    Base.metadata.create_all(engine)
    session = sessionmaker(autocommit=False, autoflush=False, bind=engine)()
    app.dependency_overrides[get_db] = lambda: session
    app.dependency_overrides[get_current_user] = lambda: {
        "sub": "usuario-test-001",
        "roles": ["administrador"],
    }
    with TestClient(app) as test_client:
        yield test_client, session
    app.dependency_overrides.clear()
    session.close()
    Base.metadata.drop_all(engine)
    engine.dispose()


def _transfer(client, headers, order, content, filename="evidence.jpg"):
    return client.post(
        f"/api/v1/ventas/pagar/{order.id_pedido}",
        data={"metodo_pago": "transferencia", "monto_pagado": str(order.total)},
        files={"evidencia": (filename, content, "application/octet-stream")},
        headers=headers,
    )


def test_cash_without_evidence_creates_sale(client, db, auth_headers):
    order, _ = _order(db)
    response = client.post(
        f"/api/v1/ventas/pagar/{order.id_pedido}",
        data={"metodo_pago": "efectivo", "monto_pagado": "20"},
        headers=auth_headers,
    )
    assert response.status_code == 201
    assert response.json()["tiene_evidencia"] is False


def test_legacy_json_cash_payment_remains_compatible(client, db, auth_headers):
    order, _ = _order(db)
    response = client.post(
        f"/api/v1/ventas/pagar/{order.id_pedido}",
        json={"metodo_pago": "efectivo", "monto_pagado": 20},
        headers=auth_headers,
    )
    assert response.status_code == 201


def test_legacy_json_transfer_still_requires_evidence(client, db, auth_headers):
    order, _ = _order(db)
    response = client.post(
        f"/api/v1/ventas/pagar/{order.id_pedido}",
        json={"metodo_pago": "transferencia", "monto_pagado": 20},
        headers=auth_headers,
    )
    assert response.status_code == 422


def test_cash_with_evidence_is_rejected(client, db, auth_headers):
    order, _ = _order(db)
    response = client.post(
        f"/api/v1/ventas/pagar/{order.id_pedido}",
        data={"metodo_pago": "efectivo", "monto_pagado": "20"},
        files={"evidencia": ("e.jpg", _image(), "image/jpeg")},
        headers=auth_headers,
    )
    assert response.status_code == 422


def test_transfer_without_evidence_is_rejected(client, db, auth_headers):
    order, _ = _order(db)
    response = client.post(
        f"/api/v1/ventas/pagar/{order.id_pedido}",
        data={"metodo_pago": "transferencia", "monto_pagado": "20"},
        headers=auth_headers,
    )
    assert response.status_code == 422


@pytest.mark.parametrize("fmt,filename", [("JPEG", "e.jpg"), ("PNG", "e.png"), ("WEBP", "e.webp")])
def test_transfer_accepts_supported_images(client, db, auth_headers, monkeypatch, fmt, filename):
    order, _ = _order(db)
    upload, _, _ = _mock_storage(monkeypatch)
    response = _transfer(client, auth_headers, order, _image(fmt), filename)
    assert response.status_code == 201
    stored = upload.await_args.args[2]
    assert stored.startswith(b"RIFF") and b"WEBP" in stored[:16]


def test_transfer_response_has_evidence_flag(client, db, auth_headers, monkeypatch):
    order, _ = _order(db)
    _mock_storage(monkeypatch)
    response = _transfer(client, auth_headers, order, _image())
    assert response.status_code == 201
    assert response.json()["tiene_evidencia"] is True


def test_transfer_response_never_exposes_private_path(client, db, auth_headers, monkeypatch):
    order, _ = _order(db)
    _mock_storage(monkeypatch)
    response = _transfer(client, auth_headers, order, _image())
    assert "evidencia_path" not in response.text
    assert EVIDENCE_BUCKET not in response.text


@pytest.mark.parametrize(
    "content",
    [b"", b"0" * (MAX_INPUT_BYTES + 1), b"not-an-image", _image(animated=True)],
    ids=["empty", "over-5mb", "corrupt", "animated"],
)
def test_invalid_evidence_is_rejected(client, db, auth_headers, monkeypatch, content):
    order, _ = _order(db)
    upload, _, _ = _mock_storage(monkeypatch)
    response = _transfer(client, auth_headers, order, content)
    assert response.status_code == 422
    upload.assert_not_awaited()


def test_invalid_payment_method_is_rejected(client, db, auth_headers):
    order, _ = _order(db)
    response = client.post(
        f"/api/v1/ventas/pagar/{order.id_pedido}",
        data={"metodo_pago": "tarjeta", "monto_pagado": "20"},
        headers=auth_headers,
    )
    assert response.status_code == 422


def test_amount_below_order_total_is_rejected(client, db, auth_headers):
    order, _ = _order(db)
    response = client.post(
        f"/api/v1/ventas/pagar/{order.id_pedido}",
        data={"metodo_pago": "efectivo", "monto_pagado": "19.99"},
        headers=auth_headers,
    )
    assert response.status_code == 422


@pytest.mark.parametrize("amount", ["NaN", "Infinity", "-Infinity"])
def test_non_finite_amount_is_rejected(client, db, auth_headers, amount):
    order, _ = _order(db)
    response = client.post(
        f"/api/v1/ventas/pagar/{order.id_pedido}",
        data={"metodo_pago": "efectivo", "monto_pagado": amount},
        headers=auth_headers,
    )
    assert response.status_code == 422


def test_amount_exactly_equal_to_total_is_accepted(client, db, auth_headers):
    order, _ = _order(db, total=20.01)
    response = client.post(
        f"/api/v1/ventas/pagar/{order.id_pedido}",
        data={"metodo_pago": "efectivo", "monto_pagado": "20.01"},
        headers=auth_headers,
    )
    assert response.status_code == 201


@pytest.mark.parametrize(
    "content",
    [b"<svg></svg>", b"%PDF-1.7", b"GIF89a"],
    ids=["svg-named-jpeg", "pdf-named-jpeg", "gif-named-jpeg"],
)
def test_misleading_filename_does_not_bypass_content_validation(
    client, db, auth_headers, monkeypatch, content
):
    order, _ = _order(db)
    upload, _, _ = _mock_storage(monkeypatch)
    response = _transfer(client, auth_headers, order, content, "evidence.jpg")
    assert response.status_code == 422
    upload.assert_not_awaited()


def test_upload_failure_rolls_back_sale_stock_and_order(rollback_client, monkeypatch):
    client, db = rollback_client
    order, product = _order(db)
    order_id = order.id_pedido
    product_id = product.id_producto
    _mock_storage(monkeypatch, upload_error=StorageOperationError("provider"))
    response = _transfer(client, {}, order, _image())
    assert response.status_code == 502
    db.expire_all()
    assert db.query(Venta).filter(Venta.id_pedido == order_id).first() is None
    assert float(db.get(ProductoAcuicola, product_id).stock_actual) == 10.0
    assert db.get(Pedido, order_id).estado == "borrador"


def test_commit_failure_deletes_uploaded_object(rollback_client, monkeypatch):
    client, db = rollback_client
    order, product = _order(db)
    order_id = order.id_pedido
    product_id = product.id_producto
    upload, _, delete = _mock_storage(monkeypatch)
    original_commit = db.commit
    monkeypatch.setattr(db, "commit", Mock(side_effect=RuntimeError("db unavailable")))
    response = _transfer(client, {}, order, _image())
    monkeypatch.setattr(db, "commit", original_commit)
    assert response.status_code == 500
    upload.assert_awaited_once()
    delete.assert_awaited_once()
    db.expire_all()
    assert db.query(Venta).filter(Venta.id_pedido == order_id).first() is None
    assert float(db.get(ProductoAcuicola, product_id).stock_actual) == 10.0
    assert db.get(Pedido, order_id).estado == "borrador"


def test_delete_compensation_failure_keeps_primary_db_error(
    rollback_client, monkeypatch, caplog
):
    client, db = rollback_client
    order, _ = _order(db)
    upload, _, delete = _mock_storage(monkeypatch)
    delete.side_effect = StorageOperationError("delete unavailable")
    monkeypatch.setattr(db, "commit", Mock(side_effect=RuntimeError("db unavailable")))
    with caplog.at_level(logging.ERROR, logger="routers.ventas"):
        response = _transfer(client, {}, order, _image())
    assert response.status_code == 500
    assert response.json()["detail"] == "Error al procesar el cobro en la base de datos."
    upload.assert_awaited_once()
    delete.assert_awaited_once()
    assert "No se pudo eliminar la evidencia privada" in caplog.text
    assert "delete unavailable" not in caplog.text


def test_historical_sale_reports_false(client, db, auth_headers):
    sale = _sale(db, owner="usuario-test-001", evidence=False)
    response = client.get(f"/api/v1/ventas/{sale.id_venta}", headers=auth_headers)
    assert response.status_code == 200
    assert response.json()["tiene_evidencia"] is False


def test_my_purchases_returns_only_authenticated_users_sales(client, db, client_auth_headers):
    own = _sale(db, owner="usuario-test-003")
    _sale(db, owner="usuario-test-001")
    response = client.get("/api/v1/ventas/mis-compras", headers=client_auth_headers)
    assert response.status_code == 200
    assert [item["id_venta"] for item in response.json()] == [own.id_venta]
    assert response.json()[0]["pedido"]["detalles"]


def test_my_purchases_requires_token(client):
    assert client.get("/api/v1/ventas/mis-compras").status_code in {401, 403}


@pytest.mark.parametrize(
    "owner,header_fixture",
    [
        ("usuario-test-001", "auth_headers"),
        ("usuario-test-002", "vendor_auth_headers"),
    ],
    ids=["admin-own-only", "vendor-own-only"],
)
def test_staff_my_purchases_still_returns_only_own(
    request, client, db, owner, header_fixture
):
    own = _sale(db, owner=owner)
    foreign = _sale(db, owner="usuario-test-003")
    response = client.get(
        "/api/v1/ventas/mis-compras",
        headers=request.getfixturevalue(header_fixture),
    )
    ids = {item["id_venta"] for item in response.json()}
    assert own.id_venta in ids
    assert foreign.id_venta not in ids


def test_my_purchases_ignores_foreign_user_query(client, db, client_auth_headers):
    own = _sale(db, owner="usuario-test-003")
    foreign = _sale(db, owner="usuario-test-001")
    response = client.get(
        "/api/v1/ventas/mis-compras?id_usuario=usuario-test-001",
        headers=client_auth_headers,
    )
    ids = {item["id_venta"] for item in response.json()}
    assert own.id_venta in ids
    assert foreign.id_venta not in ids


def test_other_partner_cannot_see_foreign_purchase_in_history(client, db, client_auth_headers):
    foreign = _sale(db, owner="usuario-test-001")
    response = client.get("/api/v1/ventas/mis-compras", headers=client_auth_headers)
    assert response.status_code == 200
    assert foreign.id_venta not in {item["id_venta"] for item in response.json()}
    assert all(
        item["pedido"]["id_usuario"] == "usuario-test-003"
        for item in response.json()
    )


def test_partner_cannot_list_global_sales(client, client_auth_headers):
    response = client.get("/api/v1/ventas/", headers=client_auth_headers)
    assert response.status_code == 403


def test_admin_can_list_global_sales(client, db, auth_headers):
    _sale(db)
    assert client.get("/api/v1/ventas/", headers=auth_headers).status_code == 200


def test_vendor_can_list_global_sales(client, db, vendor_auth_headers):
    _sale(db)
    assert client.get("/api/v1/ventas/", headers=vendor_auth_headers).status_code == 200


@pytest.mark.parametrize(
    "owner,header_fixture",
    [
        ("usuario-test-003", "client_auth_headers"),
        ("usuario-test-003", "auth_headers"),
        ("usuario-test-003", "vendor_auth_headers"),
    ],
    ids=["owner", "admin", "vendor"],
)
def test_authorized_user_can_download_evidence(
    request, client, db, monkeypatch, owner, header_fixture
):
    sale = _sale(db, owner=owner)
    _, download, _ = _mock_storage(monkeypatch, content=SIMULATED_WEBP)
    headers = request.getfixturevalue(header_fixture)
    response = client.get(f"/api/v1/ventas/{sale.id_venta}/evidencia", headers=headers)
    assert response.status_code == 200
    assert response.content == SIMULATED_WEBP
    download.assert_awaited_once()


def test_other_partner_gets_403_for_evidence(client, db, client_auth_headers, monkeypatch):
    sale = _sale(db, owner="usuario-test-001")
    _, download, _ = _mock_storage(monkeypatch)
    response = client.get(f"/api/v1/ventas/{sale.id_venta}/evidencia", headers=client_auth_headers)
    assert response.status_code == 403
    download.assert_not_awaited()


def test_sale_without_evidence_returns_404(client, db, auth_headers, monkeypatch):
    sale = _sale(db, owner="usuario-test-001", evidence=False)
    _, download, _ = _mock_storage(monkeypatch)
    response = client.get(f"/api/v1/ventas/{sale.id_venta}/evidencia", headers=auth_headers)
    assert response.status_code == 404
    download.assert_not_awaited()


def test_unknown_sale_evidence_returns_404(client, auth_headers, monkeypatch):
    _, download, _ = _mock_storage(monkeypatch)
    response = client.get(
        "/api/v1/ventas/00000000-0000-0000-0000-000000000000/evidencia",
        headers=auth_headers,
    )
    assert response.status_code == 404
    download.assert_not_awaited()


def test_evidence_response_is_webp_not_redirect(client, db, auth_headers, monkeypatch):
    sale = _sale(db)
    _mock_storage(monkeypatch)
    response = client.get(f"/api/v1/ventas/{sale.id_venta}/evidencia", headers=auth_headers)
    assert response.status_code == 200
    assert response.headers["content-type"] == "image/webp"
    assert "location" not in response.headers
    assert b"http" not in response.content.lower()


def test_history_json_never_exposes_private_path(client, db, client_auth_headers):
    _sale(db)
    response = client.get("/api/v1/ventas/mis-compras", headers=client_auth_headers)
    assert "evidencia_path" not in response.text
    assert EVIDENCE_BUCKET not in response.text


def test_global_and_detail_json_never_expose_private_path(client, db, auth_headers):
    sale = _sale(db, owner="usuario-test-001")
    global_response = client.get("/api/v1/ventas/", headers=auth_headers)
    detail_response = client.get(f"/api/v1/ventas/{sale.id_venta}", headers=auth_headers)
    assert "evidencia_path" not in global_response.text
    assert "evidencia_path" not in detail_response.text


def test_openapi_response_schema_never_exposes_private_path(client):
    openapi = client.get("/api/openapi.json").json()
    venta_schema = openapi["components"]["schemas"]["VentaResponse"]
    assert "evidencia_path" not in json.dumps(venta_schema)
    assert "tiene_evidencia" in venta_schema["properties"]


def test_my_purchases_route_is_declared_before_dynamic_sale_route():
    from routers.ventas import router

    paths = [f"/api/v1/ventas{route.path}" for route in router.routes]
    assert paths.index("/api/v1/ventas/mis-compras") < paths.index(
        "/api/v1/ventas/{id_venta}"
    )


@pytest.mark.parametrize(
    "path",
    [
        "../bad/0123456789abcdef0123456789abcdef.webp",
        "sale\\0123456789abcdef0123456789abcdef.webp",
        "sale/%2e%2e.webp",
        "sale/0123456789abcdef0123456789abcdef.webp?download=1",
        "sale/0123456789abcdef0123456789abcdef.webp#fragment",
        "sale//0123456789abcdef0123456789abcdef.webp",
        "sale/a/0123456789abcdef0123456789abcdef.webp",
        "other/0123456789abcdef0123456789abcdef.webp",
    ],
)
def test_private_paths_reject_traversal_and_wrong_locations(path):
    with pytest.raises(InvalidStoragePathError):
        validate_evidence_path(path, "sale")


def test_evidence_path_has_exact_private_shape():
    sale_id = "00000000-0000-0000-0000-000000000001"
    path = build_evidence_path(sale_id)
    assert path.split("/")[0] == sale_id
    assert len(path.split("/")) == 2
    assert path.endswith(".webp")


@pytest.mark.parametrize(
    "content",
    [b"not-webp", b"0" * (MAX_PRIVATE_DOWNLOAD_BYTES + 1)],
    ids=["invalid-signature", "oversized"],
)
def test_private_download_rejects_invalid_or_oversized_content(monkeypatch, content):
    response = Mock(status_code=200, content=content)
    monkeypatch.setattr(httpx.AsyncClient, "get", AsyncMock(return_value=response))
    config = StorageConfig("https://test.example.invalid", "secret", None, EVIDENCE_BUCKET)
    path = build_evidence_path("00000000-0000-0000-0000-000000000001")
    with pytest.raises(StorageOperationError):
        asyncio.run(download_private_evidence(config, path))


def test_migration_05_is_idempotent_and_private():
    migration = Path(__file__).parents[2] / "database" / "05_schema_evidencia_transferencias.sql"
    sql = migration.read_text(encoding="utf-8")
    assert migration.name.startswith("05_")
    assert "ADD COLUMN IF NOT EXISTS evidencia_path TEXT NULL" in sql
    assert "'evidencias-pago'" in sql
    assert "public = false" in sql
    assert "ON CONFLICT" in sql
    assert "CREATE POLICY" not in sql.upper()
