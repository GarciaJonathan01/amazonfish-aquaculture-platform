"""
AmazonFish – Router: Pedidos
CRUD de pedidos. Permite calcular subtotales, totales y descuentos automáticamente.
Aplica visibilidad y restricciones según el rol del usuario.
"""
from fastapi import APIRouter, Depends, HTTPException, status
from sqlalchemy.orm import Session
from typing import List, Optional

from decimal import Decimal
from database import get_db
from models import Pedido, DetallePedido, ProductoAcuicola, Usuario, ConfiguracionDescuentoVolumen
from schemas import PedidoCreate, PedidoResponse
from security import get_current_user
from services.descuento_volumen_service import calcular_descuento_volumen

router = APIRouter()


@router.post("/", response_model=PedidoResponse, status_code=status.HTTP_201_CREATED)
def crear_pedido(
    datos: PedidoCreate,
    db: Session = Depends(get_db),
    current_user: dict = Depends(get_current_user),
):
    """
    Crea un pedido en estado 'borrador'.
    Calcula de manera automática los subtotales y el total consultando los precios en la DB.
    """
    # Si no se especifica usuario, se asocia al usuario actual
    current_id = current_user["sub"]
    id_usuario = str(datos.id_usuario) if datos.id_usuario is not None else current_id
    if id_usuario != current_id and not {"administrador", "vendedor"}.intersection(current_user["roles"]):
        raise HTTPException(status_code=403, detail="Solo el personal puede crear pedidos para otros usuarios.")
    usuario = db.query(Usuario).filter(Usuario.id_usuario == id_usuario).first()
    if not usuario:
        raise HTTPException(status_code=404, detail="Usuario no encontrado.")

    if not datos.detalles:
        raise HTTPException(status_code=400, detail="El pedido debe contener al menos un producto.")

    nuevo_pedido = Pedido(
        id_usuario=id_usuario,
        estado="borrador",
        subtotal=0.0,
        descuento=0.0,
        total=0.0,
    )
    db.add(nuevo_pedido)
    db.flush()

    subtotal_acumulado = Decimal("0.00")
    cantidad_total_acumulada = Decimal("0.00")

    for item in datos.detalles:
        producto = db.query(ProductoAcuicola).filter(
            ProductoAcuicola.id_producto == item.id_producto,
            ProductoAcuicola.estado == True,
        ).first()

        if not producto:
            raise HTTPException(
                status_code=404,
                detail=f"Producto con ID {item.id_producto} no encontrado o inactivo.",
            )

        if item.cantidad <= 0:
            raise HTTPException(status_code=400, detail="La cantidad debe ser mayor a cero.")

        item_cantidad_dec = Decimal(str(item.cantidad))
        item_precio_dec = Decimal(str(producto.precio_unitario))
        item_subtotal_dec = item_cantidad_dec * item_precio_dec

        subtotal_acumulado += item_subtotal_dec

        detalle = DetallePedido(
            id_pedido=nuevo_pedido.id_pedido,
            id_producto=item.id_producto,
            cantidad=float(item_cantidad_dec),
            precio_unitario=producto.precio_unitario,
            subtotal=float(item_subtotal_dec),
        )
        db.add(detalle)
        cantidad_total_acumulada += item_cantidad_dec

    # Obtener configuración de descuento
    config = db.query(ConfiguracionDescuentoVolumen).filter(ConfiguracionDescuentoVolumen.id_configuracion == 1).first()
    if not config:
        # Fallback de seguridad
        config = ConfiguracionDescuentoVolumen(cantidad_umbral=30, porcentaje_descuento=5.0, activo=True)

    resultado = calcular_descuento_volumen(
        subtotal_acumulado,
        cantidad_total_acumulada,
        config
    )

    nuevo_pedido.subtotal = float(subtotal_acumulado)
    nuevo_pedido.cantidad_total = float(resultado["cantidad_total"])
    nuevo_pedido.porcentaje_descuento_aplicado = float(resultado["porcentaje_aplicado"])
    nuevo_pedido.descuento = float(resultado["monto_descuento"])
    nuevo_pedido.total = float(resultado["total"])

    db.commit()
    db.refresh(nuevo_pedido)
    return nuevo_pedido


@router.get("/", response_model=List[PedidoResponse])
def listar_pedidos(
    estado: Optional[str] = None,
    db: Session = Depends(get_db),
    current_user: dict = Depends(get_current_user),
):
    """
    Lista los pedidos.
    Los socios (clientes) solo pueden ver sus propios pedidos.
    Admins y vendedores pueden ver todo.
    """
    roles = current_user.get("roles", [])
    user_id = current_user.get("sub")

    q = db.query(Pedido)

    # Filtrar por rol
    if "administrador" not in roles and "vendedor" not in roles:
        # Es socio, solo ve los suyos
        q = q.filter(Pedido.id_usuario == user_id)

    if estado:
        q = q.filter(Pedido.estado == estado)

    return q.order_by(Pedido.fecha_pedido.desc()).all()


@router.get("/{id_pedido}", response_model=PedidoResponse)
def obtener_pedido(
    id_pedido: str,
    db: Session = Depends(get_db),
    current_user: dict = Depends(get_current_user),
):
    """Obtiene los detalles de un pedido específico."""
    pedido = db.query(Pedido).filter(Pedido.id_pedido == id_pedido).first()
    if not pedido:
        raise HTTPException(status_code=404, detail="Pedido no encontrado.")

    # Permisos
    roles = current_user.get("roles", [])
    if "administrador" not in roles and "vendedor" not in roles:
        if pedido.id_usuario != current_user.get("sub"):
            raise HTTPException(status_code=403, detail="Acceso denegado a este pedido.")

    return pedido


@router.put("/{id_pedido}", response_model=PedidoResponse)
def actualizar_pedido(
    id_pedido: str,
    datos: PedidoCreate,
    db: Session = Depends(get_db),
    current_user: dict = Depends(get_current_user),
):
    """
    Actualiza un pedido existente.
    Solo se puede modificar si está en estado 'borrador'.
    """
    pedido = db.query(Pedido).filter(Pedido.id_pedido == id_pedido).first()
    if not pedido:
        raise HTTPException(status_code=404, detail="Pedido no encontrado.")

    # Permisos
    roles = current_user.get("roles", [])
    if "administrador" not in roles and "vendedor" not in roles:
        if pedido.id_usuario != current_user.get("sub"):
            raise HTTPException(status_code=403, detail="Acceso denegado a este pedido.")

    if pedido.estado != "borrador":
        raise HTTPException(
            status_code=400,
            detail="Solo se pueden modificar pedidos en estado 'borrador'.",
        )

    # Eliminar detalles viejos
    db.query(DetallePedido).filter(DetallePedido.id_pedido == id_pedido).delete()

    subtotal_acumulado = Decimal("0.00")
    cantidad_total_acumulada = Decimal("0.00")

    for item in datos.detalles:
        producto = db.query(ProductoAcuicola).filter(
            ProductoAcuicola.id_producto == item.id_producto,
            ProductoAcuicola.estado == True,
        ).first()

        if not producto:
            raise HTTPException(
                status_code=404,
                detail=f"Producto con ID {item.id_producto} no encontrado o inactivo.",
            )

        item_cantidad_dec = Decimal(str(item.cantidad))
        item_precio_dec = Decimal(str(producto.precio_unitario))
        item_subtotal_dec = item_cantidad_dec * item_precio_dec

        subtotal_acumulado += item_subtotal_dec

        detalle = DetallePedido(
            id_pedido=pedido.id_pedido,
            id_producto=item.id_producto,
            cantidad=float(item_cantidad_dec),
            precio_unitario=producto.precio_unitario,
            subtotal=float(item_subtotal_dec),
        )
        db.add(detalle)
        cantidad_total_acumulada += item_cantidad_dec

    # Obtener configuración de descuento
    config = db.query(ConfiguracionDescuentoVolumen).filter(ConfiguracionDescuentoVolumen.id_configuracion == 1).first()
    if not config:
        config = ConfiguracionDescuentoVolumen(cantidad_umbral=30, porcentaje_descuento=5.0, activo=True)

    resultado = calcular_descuento_volumen(
        subtotal_acumulado,
        cantidad_total_acumulada,
        config
    )

    pedido.subtotal = float(subtotal_acumulado)
    pedido.cantidad_total = float(resultado["cantidad_total"])
    pedido.porcentaje_descuento_aplicado = float(resultado["porcentaje_aplicado"])
    pedido.descuento = float(resultado["monto_descuento"])
    pedido.total = float(resultado["total"])

    db.commit()
    db.refresh(pedido)
    return pedido


@router.delete("/{id_pedido}", status_code=status.HTTP_204_NO_CONTENT)
def cancelar_pedido(
    id_pedido: str,
    db: Session = Depends(get_db),
    current_user: dict = Depends(get_current_user),
):
    """
    Cancela un pedido (cambia su estado a 'cancelado').
    Solo se puede cancelar si está en estado 'borrador'.
    """
    pedido = db.query(Pedido).filter(Pedido.id_pedido == id_pedido).first()
    if not pedido:
        raise HTTPException(status_code=404, detail="Pedido no encontrado.")

    # Permisos
    roles = current_user.get("roles", [])
    if "administrador" not in roles and "vendedor" not in roles:
        if pedido.id_usuario != current_user.get("sub"):
            raise HTTPException(status_code=403, detail="Acceso denegado a este pedido.")

    if pedido.estado != "borrador":
        raise HTTPException(
            status_code=400,
            detail="Solo se pueden cancelar pedidos en estado 'borrador'.",
        )

    pedido.estado = "cancelado"
    db.commit()
