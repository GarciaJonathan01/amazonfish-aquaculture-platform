from fastapi import APIRouter, Depends, HTTPException, status
from sqlalchemy.orm import Session
from datetime import datetime

from database import get_db
from models import ConfiguracionDescuentoVolumen
from schemas import ConfiguracionDescuentoResponse, ConfiguracionDescuentoUpdate
from security import get_current_user

router = APIRouter()

@router.get("/descuento-volumen", response_model=ConfiguracionDescuentoResponse)
def obtener_configuracion_descuento(
    db: Session = Depends(get_db),
    current_user: dict = Depends(get_current_user)
):
    """
    Obtiene la configuración global de descuento por volumen (ID = 1).
    Accesible para cualquier usuario autenticado.
    Si no existe, retorna los valores por defecto (30 unidades, 5%).
    """
    config = db.query(ConfiguracionDescuentoVolumen).filter(ConfiguracionDescuentoVolumen.id_configuracion == 1).first()
    if not config:
        # En caso extremo de no existir, retornar la predeterminada sin guardarla en GET.
        # La migración/setup se encarga de que exista.
        return ConfiguracionDescuentoVolumen(
            id_configuracion=1,
            cantidad_umbral=30,
            porcentaje_descuento=5.00,
            activo=True,
            fecha_actualizacion=datetime.utcnow()
        )
    return config

@router.put("/descuento-volumen", response_model=ConfiguracionDescuentoResponse)
def actualizar_configuracion_descuento(
    datos: ConfiguracionDescuentoUpdate,
    db: Session = Depends(get_db),
    current_user: dict = Depends(get_current_user)
):
    """
    Actualiza la configuración global de descuento por volumen (ID = 1).
    Exclusivo para administradores.
    """
    roles = current_user.get("roles", [])
    if "administrador" not in roles:
        raise HTTPException(status_code=status.HTTP_403_FORBIDDEN, detail="Acceso denegado. Se requiere rol de administrador.")
        
    config = db.query(ConfiguracionDescuentoVolumen).filter(ConfiguracionDescuentoVolumen.id_configuracion == 1).first()
    if not config:
        raise HTTPException(status_code=404, detail="Configuración no encontrada.")
        
    if not (0 <= datos.porcentaje_descuento <= 100):
        raise HTTPException(status_code=422, detail="El porcentaje debe estar entre 0 y 100.")
        
    config.porcentaje_descuento = datos.porcentaje_descuento
    config.fecha_actualizacion = datetime.utcnow()
    
    db.commit()
    db.refresh(config)
    return config
