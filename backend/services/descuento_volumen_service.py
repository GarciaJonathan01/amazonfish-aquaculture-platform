from decimal import Decimal, ROUND_HALF_UP

def calcular_descuento_volumen(subtotal: Decimal, cantidad_total: Decimal, configuracion) -> dict:
    """
    Calcula el descuento por volumen según la configuración activa.
    """
    money = Decimal("0.01")
    subtotal_normalizado = Decimal(str(subtotal)).quantize(money, rounding=ROUND_HALF_UP)
    
    porcentaje = Decimal(str(configuracion.porcentaje_descuento))
    umbral = Decimal(str(configuracion.cantidad_umbral))
    
    if not configuracion.activo or cantidad_total <= umbral or porcentaje <= 0:
        return {
            "aplica_descuento": False,
            "cantidad_total": cantidad_total,
            "porcentaje_aplicado": Decimal("0.00"),
            "monto_descuento": Decimal("0.00"),
            "total": subtotal_normalizado
        }

    # Si supera el umbral y porcentaje > 0, aplicamos descuento
    monto_descuento = (subtotal_normalizado * (porcentaje / Decimal("100"))).quantize(money, rounding=ROUND_HALF_UP)
    if monto_descuento > subtotal_normalizado:
        monto_descuento = subtotal_normalizado
    total = max(Decimal("0.00"), subtotal_normalizado - monto_descuento).quantize(money, rounding=ROUND_HALF_UP)
        
    return {
        "aplica_descuento": True,
        "cantidad_total": cantidad_total,
        "porcentaje_aplicado": porcentaje,
        "monto_descuento": monto_descuento,
        "total": total
    }
