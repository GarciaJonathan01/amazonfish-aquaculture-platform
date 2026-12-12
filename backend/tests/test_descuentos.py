import pytest
from schemas import PedidoResponse
from models import ProductoAcuicola, Pedido, ConfiguracionDescuentoVolumen

def setup_productos(db):
    prod1 = ProductoAcuicola(codigo_producto="TEST-1", nombre="P1", precio_unitario=10.0, stock_actual=100.0, unidad_medida="kg", tipo_producto="balanceado")
    prod2 = ProductoAcuicola(codigo_producto="TEST-2", nombre="P2", precio_unitario=15.0, stock_actual=100.0, unidad_medida="und", tipo_producto="insumo")
    db.add(prod1)
    db.add(prod2)
    db.commit()
    return prod1, prod2

def test_descuento_30_unidades(client, db, auth_headers):
    prod1, _ = setup_productos(db)
    payload = {"detalles": [{"id_producto": prod1.id_producto, "cantidad": 30}]}
    resp = client.post("/api/v1/pedidos/", json=payload, headers=auth_headers)
    assert resp.status_code == 201
    data = resp.json()
    assert data["cantidad_total"] == 30.0
    assert data["descuento"] == 0.0
    assert data["total"] == 300.0

def test_descuento_31_unidades(client, db, auth_headers):
    prod1, _ = setup_productos(db)
    payload = {"detalles": [{"id_producto": prod1.id_producto, "cantidad": 31}]}
    resp = client.post("/api/v1/pedidos/", json=payload, headers=auth_headers)
    assert resp.status_code == 201
    data = resp.json()
    assert data["cantidad_total"] == 31.0
    assert data["porcentaje_descuento_aplicado"] == 5.0
    # 31 * 10 = 310. 5% de 310 = 15.5
    assert data["descuento"] == 15.5
    assert data["total"] == 294.5

def test_suma_varios_productos_y_tipos(client, db, auth_headers):
    prod1, prod2 = setup_productos(db)
    payload = {"detalles": [
        {"id_producto": prod1.id_producto, "cantidad": 20},
        {"id_producto": prod2.id_producto, "cantidad": 11}
    ]}
    resp = client.post("/api/v1/pedidos/", json=payload, headers=auth_headers)
    assert resp.status_code == 201
    data = resp.json()
    assert data["cantidad_total"] == 31.0
    # Subtotal: (20*10) + (11*15) = 200 + 165 = 365. 5% = 18.25
    assert data["descuento"] == 18.25
    assert data["total"] == 346.75

def test_redondeo_monetario(client, db, auth_headers):
    prod1, _ = setup_productos(db)
    prod1.precio_unitario = 10.33
    db.commit()
    # 31 * 10.33 = 320.23
    # 5% de 320.23 = 16.0115 -> redondeo a 16.01
    payload = {"detalles": [{"id_producto": prod1.id_producto, "cantidad": 31}]}
    resp = client.post("/api/v1/pedidos/", json=payload, headers=auth_headers)
    data = resp.json()
    assert data["descuento"] == 16.01
    assert data["total"] == 304.22

from services.descuento_volumen_service import calcular_descuento_volumen
from decimal import Decimal

def test_total_nunca_negativo():
    # Se prueba directamente el servicio para un caso extremo sin golpear la restricción SQL
    # Simulamos subtotal 100, descuento 150%
    class MockConfig:
        activo = True
        cantidad_umbral = 30
        porcentaje_descuento = 150.0

    resultado = calcular_descuento_volumen(Decimal("100.00"), Decimal("31.00"), MockConfig())
    assert resultado["total"] == Decimal("0.00")
    assert resultado["monto_descuento"] == Decimal("100.00")

def test_configuracion_inactiva(client, db, auth_headers):
    prod1, _ = setup_productos(db)
    config = db.query(ConfiguracionDescuentoVolumen).first()
    config.activo = False
    db.commit()
    
    payload = {"detalles": [{"id_producto": prod1.id_producto, "cantidad": 31}]}
    resp = client.post("/api/v1/pedidos/", json=payload, headers=auth_headers)
    data = resp.json()
    assert data["descuento"] == 0.0
    
    config.activo = True
    db.commit()

def test_get_config_sin_token(client):
    resp = client.get("/api/v1/configuracion/descuento-volumen")
    assert resp.status_code == 401  # FastAPI HTTPBearer missing token

def test_get_config_admin(client, auth_headers):
    resp = client.get("/api/v1/configuracion/descuento-volumen", headers=auth_headers)
    assert resp.status_code == 200

def test_get_config_vendedor(client, vendor_auth_headers):
    resp = client.get("/api/v1/configuracion/descuento-volumen", headers=vendor_auth_headers)
    assert resp.status_code == 200

def test_get_config_socio(client, client_auth_headers):
    resp = client.get("/api/v1/configuracion/descuento-volumen", headers=client_auth_headers)
    assert resp.status_code == 200

def test_admin_actualiza_config(client, auth_headers):
    # admin headers = auth_headers
    payload = {"porcentaje_descuento": 8.0}
    resp = client.put("/api/v1/configuracion/descuento-volumen", json=payload, headers=auth_headers)
    assert resp.status_code == 200
    data = resp.json()
    assert data["porcentaje_descuento"] == 8.0

def test_put_config_sin_token(client):
    payload = {"porcentaje_descuento": 8.0}
    resp = client.put("/api/v1/configuracion/descuento-volumen", json=payload)
    assert resp.status_code == 401

def test_vendedor_recibe_403(client, vendor_auth_headers):
    payload = {"porcentaje_descuento": 10.0}
    resp = client.put("/api/v1/configuracion/descuento-volumen", json=payload, headers=vendor_auth_headers)
    assert resp.status_code == 403

def test_socio_recibe_403(client, client_auth_headers):
    payload = {"porcentaje_descuento": 10.0}
    resp = client.put("/api/v1/configuracion/descuento-volumen", json=payload, headers=client_auth_headers)
    assert resp.status_code == 403

def test_porcentaje_menor_0(client, auth_headers):
    payload = {"porcentaje_descuento": -1.0}
    resp = client.put("/api/v1/configuracion/descuento-volumen", json=payload, headers=auth_headers)
    assert resp.status_code == 422

def test_porcentaje_mayor_100(client, auth_headers):
    payload = {"porcentaje_descuento": 101.0}
    resp = client.put("/api/v1/configuracion/descuento-volumen", json=payload, headers=auth_headers)
    assert resp.status_code == 422

def test_pedido_nuevo_usa_8_porciento(client, db, auth_headers):
    prod1, _ = setup_productos(db)
    client.put("/api/v1/configuracion/descuento-volumen", json={"porcentaje_descuento": 8.0}, headers=auth_headers)
    
    payload = {"detalles": [{"id_producto": prod1.id_producto, "cantidad": 31}]}
    resp = client.post("/api/v1/pedidos/", json=payload, headers=auth_headers)
    data = resp.json()
    assert data["porcentaje_descuento_aplicado"] == 8.0
    
    client.put("/api/v1/configuracion/descuento-volumen", json={"porcentaje_descuento": 5.0}, headers=auth_headers)

def test_pedido_anterior_no_cambia(client, db, auth_headers):
    prod1, _ = setup_productos(db)
    payload = {"detalles": [{"id_producto": prod1.id_producto, "cantidad": 31}]}
    resp = client.post("/api/v1/pedidos/", json=payload, headers=auth_headers)
    id_pedido = resp.json()["id_pedido"]
    
    # Cambiamos política
    client.put("/api/v1/configuracion/descuento-volumen", json={"porcentaje_descuento": 10.0}, headers=auth_headers)
    
    resp_get = client.get(f"/api/v1/pedidos/{id_pedido}", headers=auth_headers)
    assert resp_get.json()["porcentaje_descuento_aplicado"] == 5.0
    
    client.put("/api/v1/configuracion/descuento-volumen", json={"porcentaje_descuento": 5.0}, headers=auth_headers)

def test_borrador_actualizado_recalcula(client, db, auth_headers):
    prod1, _ = setup_productos(db)
    payload = {"detalles": [{"id_producto": prod1.id_producto, "cantidad": 31}]}
    resp = client.post("/api/v1/pedidos/", json=payload, headers=auth_headers)
    id_pedido = resp.json()["id_pedido"]
    
    # Cambiamos política
    client.put("/api/v1/configuracion/descuento-volumen", json={"porcentaje_descuento": 10.0}, headers=auth_headers)
    
    # Actualizamos el pedido con los mismos productos, debería usar el 10%
    resp_put = client.put(f"/api/v1/pedidos/{id_pedido}", json=payload, headers=auth_headers)
    assert resp_put.json()["porcentaje_descuento_aplicado"] == 10.0
    
    client.put("/api/v1/configuracion/descuento-volumen", json={"porcentaje_descuento": 5.0}, headers=auth_headers)

def test_payload_con_descuento_manual_recibe_422(client, db, auth_headers):
    prod1, _ = setup_productos(db)
    payload = {
        "descuento": 10.0,
        "detalles": [{"id_producto": prod1.id_producto, "cantidad": 20}]
    }
    resp = client.post("/api/v1/pedidos/", json=payload, headers=auth_headers)
    assert resp.status_code == 422

def test_pago_conserva_valores_historicos(client, db, auth_headers):
    prod1, _ = setup_productos(db)
    payload = {"detalles": [{"id_producto": prod1.id_producto, "cantidad": 31}]}
    resp = client.post("/api/v1/pedidos/", json=payload, headers=auth_headers)
    id_pedido = resp.json()["id_pedido"]
    total = resp.json()["total"]
    
    client.put("/api/v1/configuracion/descuento-volumen", json={"porcentaje_descuento": 10.0}, headers=auth_headers)
    
    pay_payload = {"metodo_pago": "efectivo", "monto_pagado": total}
    resp_pay = client.post(f"/api/v1/ventas/pagar/{id_pedido}", data=pay_payload, headers=auth_headers)
    assert resp_pay.status_code == 201
    
    # El descuento_aplicado debe seguir siendo 5.0, no 10.0
    resp_get = client.get(f"/api/v1/pedidos/{id_pedido}", headers=auth_headers)
    assert resp_get.json()["porcentaje_descuento_aplicado"] == 5.0
    
    client.put("/api/v1/configuracion/descuento-volumen", json={"porcentaje_descuento": 5.0}, headers=auth_headers)

def test_campos_historicos_opcionales(client, db):
    # Simula un pedido antiguo (sin cantidad_total ni porcentaje_descuento_aplicado)
    # y valida que Pydantic puede serializarlo sin errores.
    import uuid
    from datetime import datetime
    
    ped = Pedido(
        id_pedido=str(uuid.uuid4()),
        id_usuario="00000000-0000-0000-0000-000000000000",
        estado="pagado",
        fecha_pedido=datetime.utcnow(),
        subtotal=100.0,
        descuento=0.0,
        total=100.0,
        cantidad_total=None,
        porcentaje_descuento_aplicado=None
    )
    db.add(ped)
    # Se ignora persistir detalles reales para no complicar test
    
    # Pydantic validation manual
    resp = PedidoResponse.model_validate(ped)
    assert resp.cantidad_total is None
    assert resp.porcentaje_descuento_aplicado is None

def test_redondeo_normalizacion_sin_descuento(client, db, auth_headers):
    # Forzamos un subtotal con decimales extras creando un producto con precio_unitario 10.005
    prod = ProductoAcuicola(codigo_producto="TEST-ROUND-1", nombre="PR1", precio_unitario=10.005, stock_actual=100.0, unidad_medida="kg", tipo_producto="balanceado")
    db.add(prod)
    db.commit()
    
    payload = {"detalles": [{"id_producto": prod.id_producto, "cantidad": 1}]}
    resp = client.post("/api/v1/pedidos/", json=payload, headers=auth_headers)
    assert resp.status_code == 201
    data = resp.json()
    assert data["cantidad_total"] == 1.0
    assert data["total"] == 10.01  # 10.005 redondea a 10.01

def test_redondeo_normalizacion_con_descuento(client, db, auth_headers):
    # Usamos 100.5
    # 100.5 * 31 = 3115.5
    # Descuento 5% de 3115.5 = 155.775 -> 155.78
    # Total = 3115.5 - 155.78 = 2959.72
    prod = ProductoAcuicola(codigo_producto="TEST-ROUND-2", nombre="PR2", precio_unitario=100.5, stock_actual=100.0, unidad_medida="kg", tipo_producto="balanceado")
    db.add(prod)
    db.commit()
    
    payload = {"detalles": [{"id_producto": prod.id_producto, "cantidad": 31}]}
    resp = client.post("/api/v1/pedidos/", json=payload, headers=auth_headers)
    assert resp.status_code == 201
    data = resp.json()
    assert data["total"] == 2959.72

def test_porcentaje_cero(client, db, auth_headers):
    prod1, _ = setup_productos(db)
    client.put("/api/v1/configuracion/descuento-volumen", json={"porcentaje_descuento": 0.0}, headers=auth_headers)
    
    payload = {"detalles": [{"id_producto": prod1.id_producto, "cantidad": 31}]}
    resp = client.post("/api/v1/pedidos/", json=payload, headers=auth_headers)
    assert resp.status_code == 201
    data = resp.json()
    assert data["porcentaje_descuento_aplicado"] == 0.0
    assert data["descuento"] == 0.0
    assert data["total"] == 310.0
    
    client.put("/api/v1/configuracion/descuento-volumen", json={"porcentaje_descuento": 5.0}, headers=auth_headers)

def test_id_usuario_en_pedido_create(client, db, auth_headers):
    prod1, _ = setup_productos(db)
    # Crear un usuario extra para asignarle el pedido
    from models import Persona, Usuario
    from security import get_password_hash
    import uuid
    id_per = str(uuid.uuid4())
    id_usr = str(uuid.uuid4())
    p = Persona(id_persona=id_per, nombres="Ext", apellidos="Ext", identificacion="99999", correo="extra@example.com")
    u = Usuario(id_usuario=id_usr, id_persona=id_per, username="extra_usr", password_hash=get_password_hash("test"), estado=True)
    db.add(p)
    db.add(u)
    db.commit()

    payload = {
        "id_usuario": id_usr,
        "detalles": [{"id_producto": prod1.id_producto, "cantidad": 10}]
    }
    resp = client.post("/api/v1/pedidos/", json=payload, headers=auth_headers)
    assert resp.status_code == 201
    data = resp.json()
    assert data["id_usuario"] == id_usr
