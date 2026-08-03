-- Migración 05: evidencia privada para pagos por transferencia

ALTER TABLE ventas
    ADD COLUMN IF NOT EXISTS evidencia_path TEXT NULL;

INSERT INTO storage.buckets (id, name, public)
VALUES ('evidencias-pago', 'evidencias-pago', false)
ON CONFLICT (id) DO UPDATE
SET name = EXCLUDED.name,
    public = false;
