-- Migración para añadir soporte de imágenes a los productos acuícolas
ALTER TABLE public.productos_acuicola
ADD COLUMN IF NOT EXISTS imagen_url TEXT NULL;
