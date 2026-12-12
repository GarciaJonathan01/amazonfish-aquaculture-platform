"""
AmazonFish – Router: Productos Acuícolas
Usa el patrón Factory Method para crear cada tipo de producto
con código dinámico autogenerado.
"""
from fastapi import APIRouter, Depends, HTTPException, status, UploadFile, File
from sqlalchemy.orm import Session
from typing import List, Optional
import logging

logger = logging.getLogger(__name__)

from database import get_db
from models import ProductoAcuicola
from schemas import (
    BalanceadoCreate, InsumoCreate, MedicamentoCreate, EquipoCreate,
    ProductoResponse, ProductoUpdate,
)
from services.producto_factory import get_factory
from security import get_current_user, require_role

from services.image_processing import (
    sanitize_product_image, MAX_INPUT_BYTES,
    EmptyImageError, ImageTooLargeError, InvalidImageError, AnimatedImageError
)
from services.storage import (
    load_storage_config, build_object_path, upload_object, delete_object, extract_object_path,
    StorageConfigurationError, StorageOperationError, InvalidStoragePathError
)
router = APIRouter()
admin_only = require_role("administrador")


@router.get("/", response_model=List[ProductoResponse])
def listar_productos(
    tipo: Optional[str] = None,
    db: Session = Depends(get_db),
    _: dict = Depends(get_current_user),
):
    """Lista productos activos. Filtra opcionalmente por tipo."""
    q = db.query(ProductoAcuicola).filter(ProductoAcuicola.estado == True)
    if tipo:
        q = q.filter(ProductoAcuicola.tipo_producto == tipo)
    return q.all()


@router.post("/balanceado", response_model=ProductoResponse, status_code=status.HTTP_201_CREATED)
def crear_balanceado(
    datos: BalanceadoCreate,
    db: Session = Depends(get_db),
    _: dict = Depends(admin_only),
):
    """Crea un balanceado usando el Factory Method. Código: PROD-BAL-YYYY-NNNN"""
    factory = get_factory("balanceado")
    producto = factory.crear(datos.model_dump(exclude={"tipo_producto"}), db)
    db.add(producto)
    db.commit()
    db.refresh(producto)
    return producto


@router.post("/insumo", response_model=ProductoResponse, status_code=status.HTTP_201_CREATED)
def crear_insumo(
    datos: InsumoCreate,
    db: Session = Depends(get_db),
    _: dict = Depends(admin_only),
):
    """Crea un insumo acuícola. Código: PROD-INS-YYYY-NNNN"""
    factory = get_factory("insumo")
    producto = factory.crear(datos.model_dump(exclude={"tipo_producto"}), db)
    db.add(producto)
    db.commit()
    db.refresh(producto)
    return producto


@router.post("/medicamento", response_model=ProductoResponse, status_code=status.HTTP_201_CREATED)
def crear_medicamento(
    datos: MedicamentoCreate,
    db: Session = Depends(get_db),
    _: dict = Depends(admin_only),
):
    """Crea un medicamento acuícola. Código: PROD-MED-YYYY-NNNN"""
    factory = get_factory("medicamento")
    producto = factory.crear(datos.model_dump(exclude={"tipo_producto"}), db)
    db.add(producto)
    db.commit()
    db.refresh(producto)
    return producto


@router.post("/equipo", response_model=ProductoResponse, status_code=status.HTTP_201_CREATED)
def crear_equipo(
    datos: EquipoCreate,
    db: Session = Depends(get_db),
    _: dict = Depends(admin_only),
):
    """Crea un equipo acuícola. Código: PROD-EQU-YYYY-NNNN"""
    factory = get_factory("equipo")
    producto = factory.crear(datos.model_dump(exclude={"tipo_producto"}), db)
    db.add(producto)
    db.commit()
    db.refresh(producto)
    return producto


@router.get("/{id_producto}", response_model=ProductoResponse)
def obtener_producto(
    id_producto: str,
    db: Session = Depends(get_db),
    _: dict = Depends(get_current_user),
):
    p = db.query(ProductoAcuicola).filter(ProductoAcuicola.id_producto == id_producto).first()
    if not p:
        raise HTTPException(status_code=404, detail="Producto no encontrado.")
    return p


@router.put("/{id_producto}", response_model=ProductoResponse)
def actualizar_producto(
    id_producto: str,
    datos: ProductoUpdate,
    db: Session = Depends(get_db),
    _: dict = Depends(admin_only),
):
    p = db.query(ProductoAcuicola).filter(ProductoAcuicola.id_producto == id_producto).first()
    if not p:
        raise HTTPException(status_code=404, detail="Producto no encontrado.")
    for campo, valor in datos.model_dump(exclude_none=True).items():
        setattr(p, campo, valor)
    db.commit()
    db.refresh(p)
    return p


@router.delete("/{id_producto}", status_code=status.HTTP_204_NO_CONTENT)
def eliminar_producto(
    id_producto: str,
    db: Session = Depends(get_db),
    _: dict = Depends(admin_only),
):
    p = db.query(ProductoAcuicola).filter(ProductoAcuicola.id_producto == id_producto).first()
    if not p:
        raise HTTPException(status_code=404, detail="Producto no encontrado.")
    p.estado = False
    db.commit()


@router.post("/{id_producto}/imagen", response_model=ProductoResponse)
async def subir_imagen_producto(
    id_producto: str,
    archivo: UploadFile = File(...),
    db: Session = Depends(get_db),
    _: dict = Depends(require_role("administrador")),
):
    """Sube o reemplaza la imagen de un producto."""
    p = db.query(ProductoAcuicola).filter(ProductoAcuicola.id_producto == id_producto).first()
    if not p:
        raise HTTPException(status_code=404, detail="Producto no encontrado.")

    data = await archivo.read(MAX_INPUT_BYTES + 1)

    try:
        sanitized_data = sanitize_product_image(data)
    except EmptyImageError:
        raise HTTPException(status_code=400, detail="El archivo está vacío.")
    except ImageTooLargeError:
        raise HTTPException(status_code=413, detail="El archivo excede el tamaño máximo permitido.")
    except (InvalidImageError, AnimatedImageError) as e:
        raise HTTPException(status_code=415, detail=str(e))

    try:
        config = load_storage_config()
    except StorageConfigurationError:
        raise HTTPException(status_code=503, detail="Servicio de almacenamiento no configurado correctamente.")

    try:
        nueva_ruta = build_object_path(id_producto)
    except InvalidStoragePathError:
        raise HTTPException(status_code=500, detail="Error interno al generar la ruta de almacenamiento.")

    try:
        nueva_url = await upload_object(config, nueva_ruta, sanitized_data)
    except StorageOperationError:
        raise HTTPException(status_code=502, detail="Error al subir la imagen al almacenamiento externo.")

    url_anterior = p.imagen_url

    try:
        p.imagen_url = nueva_url
        db.commit()
    except Exception:
        try:
            db.rollback()
        except Exception:
            logger.error("No fue posible realizar rollback")

        try:
            await delete_object(config, nueva_ruta)
        except Exception:
            logger.error("No fue posible limpiar la nueva imagen")

        logger.error("Falló el commit de la imagen del producto")
        raise HTTPException(status_code=500, detail="Error interno al actualizar la base de datos.")

    try:
        db.refresh(p)
    except Exception:
        logger.error("Falló la recarga del producto después del commit")
        raise HTTPException(status_code=500, detail="Error interno al actualizar la base de datos.")

    if url_anterior:
        try:
            ruta_anterior = extract_object_path(config, url_anterior, id_producto)
            await delete_object(config, ruta_anterior)
        except InvalidStoragePathError:
            logger.warning("La referencia de imagen anterior no es válida")
        except StorageOperationError:
            logger.warning("No fue posible eliminar la imagen anterior")

    return p
