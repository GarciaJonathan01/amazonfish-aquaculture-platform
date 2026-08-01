import io
import warnings
from PIL import Image, UnidentifiedImageError, ImageOps

MAX_INPUT_BYTES = 5 * 1024 * 1024
MAX_OUTPUT_BYTES = 5 * 1024 * 1024
MAX_PIXELS = 16_000_000
MAX_DIMENSION = 4096
ALLOWED_FORMATS = {"JPEG", "PNG", "WEBP"}

class ImageProcessingError(Exception): pass
class EmptyImageError(ImageProcessingError): pass
class ImageTooLargeError(ImageProcessingError): pass
class InvalidImageError(ImageProcessingError): pass
class AnimatedImageError(ImageProcessingError): pass

def sanitize_product_image(data: bytes) -> bytes:
    if not data:
        raise EmptyImageError("La imagen está vacía.")

    if len(data) > MAX_INPUT_BYTES:
        raise ImageTooLargeError("La imagen excede el tamaño máximo permitido de entrada.")

    try:
        with warnings.catch_warnings():
            warnings.simplefilter("error", Image.DecompressionBombWarning)

            with Image.open(io.BytesIO(data), formats=list(ALLOWED_FORMATS)) as img:
                if getattr(img, "n_frames", 1) > 1:
                    raise AnimatedImageError("No se permiten imágenes animadas.")

                w, h = img.size
                if w <= 0 or h <= 0:
                    raise InvalidImageError("Dimensiones inválidas.")

                if w * h > MAX_PIXELS:
                    raise InvalidImageError("La imagen excede los píxeles permitidos.")

                img.verify()
    except (Image.DecompressionBombError, Image.DecompressionBombWarning):
        raise InvalidImageError("Bomba de descompresión detectada.")
    except UnidentifiedImageError:
        raise InvalidImageError("Formato no identificado o inválido.")
    except (OSError, SyntaxError, ValueError, TypeError):
        raise InvalidImageError("Imposible procesar la imagen (truncada o corrupta).")

    try:
        with warnings.catch_warnings():
            warnings.simplefilter("error", Image.DecompressionBombWarning)

            with Image.open(io.BytesIO(data), formats=list(ALLOWED_FORMATS)) as img:
                img.load()

                if getattr(img, "n_frames", 1) > 1:
                    raise AnimatedImageError("No se permiten imágenes animadas.")

                w, h = img.size
                if w <= 0 or h <= 0:
                    raise InvalidImageError("Dimensiones inválidas.")

                if w * h > MAX_PIXELS:
                    raise InvalidImageError("La imagen excede los píxeles permitidos.")

                try:
                    img = ImageOps.exif_transpose(img)
                except (OSError, SyntaxError, ValueError, TypeError):
                    pass

                if img.width > MAX_DIMENSION or img.height > MAX_DIMENSION:
                    img.thumbnail((MAX_DIMENSION, MAX_DIMENSION), Image.Resampling.LANCZOS)

                # Preservar transparencia
                if img.mode in ("RGBA", "P"):
                    if img.mode == "P" and "transparency" in img.info:
                        img = img.convert("RGBA")
                    elif img.mode == "P":
                        img = img.convert("RGB")
                    elif img.mode == "RGBA":
                        pass
                else:
                    img = img.convert("RGB")

                out_buffer = io.BytesIO()
                # Sin exif y metadata por defecto en webp
                img.save(out_buffer, format="WEBP")
                out_data = out_buffer.getvalue()

    except (Image.DecompressionBombError, Image.DecompressionBombWarning):
        raise InvalidImageError("Bomba de descompresión detectada en carga.")
    except UnidentifiedImageError:
        raise InvalidImageError("Formato no identificado o inválido en carga.")
    except (OSError, SyntaxError, ValueError, TypeError):
        raise InvalidImageError("Imposible cargar la imagen (truncada o corrupta).")

    if not out_data:
        raise InvalidImageError("La imagen resultante está vacía tras el procesamiento.")

    if len(out_data) > MAX_OUTPUT_BYTES:
        raise ImageTooLargeError("La imagen resultante excede el límite de salida.")

    return out_data
