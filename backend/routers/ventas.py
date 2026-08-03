"""
AmazonFish – Router: Ventas.
Registro transaccional de cobros, historial propio y evidencias privadas.
"""
import logging
from decimal import Decimal
from typing import List

from fastapi import APIRouter, Depends, File, Form, HTTPException, Request, Response, UploadFile, status
from pydantic import ValidationError
from sqlalchemy.orm import Session

from database import get_db
from models import Pedido, ProductoAcuicola, Venta
from schemas import VentaCreate, VentaResponse
from security import get_current_user, require_role
from services.evidence_storage import (
    build_evidence_path,
    delete_private_evidence,
    download_private_evidence,
    load_evidence_storage_config,
    upload_private_evidence,
    validate_evidence_path,
)
from services.image_processing import MAX_INPUT_BYTES, ImageProcessingError, sanitize_product_image
from services.storage import InvalidStoragePathError, StorageOperationError

router = APIRouter()
logger = logging.getLogger(__name__)


@router.post("/pagar/{id_pedido}", response_model=VentaResponse, status_code=status.HTTP_201_CREATED)
async def registrar_pago(
    id_pedido: str,
    request: Request,
    metodo_pago: str | None = Form(None),
    monto_pagado: Decimal | None = Form(None),
    evidencia: UploadFile | None = File(None),
    db: Session = Depends(get_db),
    current_user: dict = Depends(require_role("vendedor")),
):
    """Registra un cobro y descuenta stock dentro de una única transacción."""
    media_type = request.headers.get("content-type", "").split(";", 1)[0].lower()
    if media_type == "application/json":
        try:
            datos = VentaCreate.model_validate(await request.json())
        except (ValidationError, ValueError) as exc:
            raise HTTPException(status_code=422, detail="Datos de pago no válidos.") from exc
        metodo_pago = datos.metodo_pago
        monto_pagado = datos.monto_pagado
    elif media_type not in {"multipart/form-data", "application/x-www-form-urlencoded"}:
        raise HTTPException(status_code=415, detail="Tipo de contenido no soportado.")

    if metodo_pago is None or monto_pagado is None:
        raise HTTPException(status_code=422, detail="Método y monto de pago son obligatorios.")
    if metodo_pago not in {"efectivo", "transferencia"}:
        raise HTTPException(status_code=422, detail="Método de pago no válido.")
    if metodo_pago == "efectivo" and evidencia is not None:
        raise HTTPException(status_code=422, detail="El pago en efectivo no admite evidencia.")
    if metodo_pago == "transferencia" and evidencia is None:
        raise HTTPException(status_code=422, detail="La evidencia es obligatoria para transferencias.")

    pedido = db.query(Pedido).filter(Pedido.id_pedido == id_pedido).first()
    if not pedido:
        raise HTTPException(status_code=404, detail="Pedido no encontrado.")
    if pedido.estado != "borrador":
        raise HTTPException(
            status_code=400,
            detail=(
                f"El pedido ya está en estado '{pedido.estado}'. "
                "Solo se pueden pagar borradores."
            ),
        )
    if not monto_pagado.is_finite() or monto_pagado < Decimal(str(pedido.total)):
        raise HTTPException(status_code=422, detail="El monto pagado no cubre el total del pedido.")

    sanitized_evidence: bytes | None = None
    if evidencia is not None:
        try:
            sanitized_evidence = sanitize_product_image(
                await evidencia.read(MAX_INPUT_BYTES + 1)
            )
        except ImageProcessingError as exc:
            raise HTTPException(status_code=422, detail=str(exc)) from exc
        finally:
            await evidencia.close()

    locked_products = []
    for detalle in pedido.detalles:
        producto = (
            db.query(ProductoAcuicola)
            .filter(ProductoAcuicola.id_producto == detalle.id_producto)
            .with_for_update()
            .first()
        )
        if not producto:
            raise HTTPException(
                status_code=404, detail=f"Producto '{detalle.id_producto}' no encontrado."
            )
        if not producto.estado:
            raise HTTPException(
                status_code=400,
                detail=f"El producto '{producto.nombre}' está inactivo y no se puede vender.",
            )
        stock_actual = Decimal(str(producto.stock_actual))
        cantidad = Decimal(str(detalle.cantidad))
        if stock_actual < cantidad:
            raise HTTPException(
                status_code=400,
                detail=(
                    f"Stock insuficiente para '{producto.nombre}'. "
                    f"Disponible: {producto.stock_actual} {producto.unidad_medida}, "
                    f"Requerido: {detalle.cantidad} {producto.unidad_medida}."
                ),
            )
        locked_products.append((producto, detalle))

    for producto, detalle in locked_products:
        producto.stock_actual = Decimal(str(producto.stock_actual)) - Decimal(
            str(detalle.cantidad)
        )

    nueva_venta = Venta(
        id_pedido=pedido.id_pedido,
        metodo_pago=metodo_pago,
        monto_pagado=monto_pagado,
    )
    db.add(nueva_venta)
    pedido.estado = "pagado"

    storage_config = None
    uploaded_path = None
    try:
        db.flush()
        if sanitized_evidence is not None:
            storage_config = load_evidence_storage_config()
            uploaded_path = build_evidence_path(str(nueva_venta.id_venta))
            await upload_private_evidence(storage_config, uploaded_path, sanitized_evidence)
            nueva_venta.evidencia_path = uploaded_path
        db.commit()
    except StorageOperationError as exc:
        db.rollback()
        raise HTTPException(status_code=502, detail="No se pudo almacenar la evidencia.") from exc
    except Exception as exc:
        db.rollback()
        if storage_config is not None and uploaded_path is not None:
            try:
                await delete_private_evidence(storage_config, uploaded_path)
            except StorageOperationError:
                logger.error(
                    "No se pudo eliminar la evidencia privada tras fallar el commit."
                )
        raise HTTPException(status_code=500, detail="Error al procesar el cobro en la base de datos.") from exc

    db.refresh(nueva_venta)
    return nueva_venta


@router.get("/", response_model=List[VentaResponse])
def listar_ventas(
    db: Session = Depends(get_db),
    current_user: dict = Depends(require_role("vendedor")),
):
    """Lista todas las ventas registradas para vendedores y administradores."""
    return db.query(Venta).order_by(Venta.fecha_venta.desc()).all()


@router.get("/mis-compras", response_model=List[VentaResponse])
def listar_mis_compras(
    db: Session = Depends(get_db),
    current_user: dict = Depends(get_current_user),
):
    """Lista exclusivamente las compras del usuario autenticado."""
    return (
        db.query(Venta)
        .join(Pedido, Venta.id_pedido == Pedido.id_pedido)
        .filter(Pedido.id_usuario == current_user["sub"])
        .order_by(Venta.fecha_venta.desc())
        .all()
    )


@router.get("/{id_venta}/evidencia")
async def obtener_evidencia(
    id_venta: str,
    db: Session = Depends(get_db),
    current_user: dict = Depends(get_current_user),
):
    """Descarga evidencia privada para personal autorizado o dueño de la compra."""
    venta = db.query(Venta).filter(Venta.id_venta == id_venta).first()
    if not venta or not venta.evidencia_path:
        raise HTTPException(status_code=404, detail="Evidencia no encontrada.")

    roles = set(current_user.get("roles", []))
    is_staff = bool(roles.intersection({"administrador", "vendedor"}))
    is_owner = str(venta.pedido.id_usuario) == str(current_user["sub"])
    if not is_staff and not is_owner:
        raise HTTPException(status_code=403, detail="No tiene acceso a esta evidencia.")

    try:
        validate_evidence_path(venta.evidencia_path, str(venta.id_venta))
        content = await download_private_evidence(
            load_evidence_storage_config(), venta.evidencia_path
        )
    except (InvalidStoragePathError, StorageOperationError) as exc:
        raise HTTPException(status_code=502, detail="No se pudo recuperar la evidencia.") from exc
    return Response(content=content, media_type="image/webp")


@router.get("/{id_venta}", response_model=VentaResponse)
def obtener_venta(
    id_venta: str,
    db: Session = Depends(get_db),
    current_user: dict = Depends(require_role("vendedor")),
):
    """Obtiene el detalle de una venta específica."""
    venta = db.query(Venta).filter(Venta.id_venta == id_venta).first()
    if not venta:
        raise HTTPException(status_code=404, detail="Venta no encontrada.")
    return venta
