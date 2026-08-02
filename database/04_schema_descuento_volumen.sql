-- Migración 04: Configuración de Descuento por Volumen y Actualización de Pedidos

CREATE TABLE IF NOT EXISTS configuracion_descuento_volumen (
    id_configuracion INTEGER PRIMARY KEY,
    cantidad_umbral INTEGER NOT NULL DEFAULT 30,
    porcentaje_descuento NUMERIC(5, 2) NOT NULL DEFAULT 5.00,
    activo BOOLEAN NOT NULL DEFAULT TRUE,
    fecha_actualizacion TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    CONSTRAINT chk_id_configuracion CHECK (id_configuracion = 1),
    CONSTRAINT chk_cantidad_umbral CHECK (cantidad_umbral >= 0),
    CONSTRAINT chk_porcentaje_descuento CHECK (porcentaje_descuento >= 0 AND porcentaje_descuento <= 100)
);

-- Inserción idempotente del registro único (singleton)
INSERT INTO configuracion_descuento_volumen (id_configuracion, cantidad_umbral, porcentaje_descuento, activo)
VALUES (1, 30, 5.00, true)
ON CONFLICT (id_configuracion) DO NOTHING;

-- Agregar columnas históricas a pedidos (nullable para compatibilidad con pedidos antiguos)
ALTER TABLE pedidos ADD COLUMN IF NOT EXISTS cantidad_total NUMERIC(10, 2) NULL;
ALTER TABLE pedidos ADD COLUMN IF NOT EXISTS porcentaje_descuento_aplicado NUMERIC(5, 2) NULL;
