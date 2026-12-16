import base64
import binascii
from io import BytesIO
import warnings

from PIL import Image, ImageOps, UnidentifiedImageError

MAX_RAW_PHOTO_BYTES = 5 * 1024 * 1024
MAX_IMAGE_WIDTH = 4096
MAX_IMAGE_HEIGHT = 4096
MAX_IMAGE_PIXELS = 16_000_000
ALLOWED_IMAGE_FORMATS = ("JPEG", "PNG", "WEBP", "GIF")
THUMBNAIL_SIZE = (96, 96)
THUMBNAIL_QUALITY = 75


def build_profile_photo_thumbnail(raw_photo: str | None) -> str | None:
    """Return a bounded base64 JPEG thumbnail for a stored profile photo, or None."""
    if not raw_photo or not isinstance(raw_photo, str):
        return None

    payload = raw_photo.strip()
    if not payload:
        return None

    if payload.startswith("data:image/"):
        header, sep, encoded = payload.partition(",")
        if not sep:
            return None
        mime = header[5:].split(";", 1)[0].strip().lower()
        if mime not in {"image/jpeg", "image/jpg", "image/png", "image/webp", "image/gif"}:
            return None
        payload = encoded.strip()

    # Fast bound check before decoding base64 (~4/3 expansion).
    if len(payload) > int(MAX_RAW_PHOTO_BYTES * 1.4):
        return None

    try:
        decoded = base64.b64decode(payload, validate=True)
    except (binascii.Error, ValueError):
        return None

    if not decoded or len(decoded) > MAX_RAW_PHOTO_BYTES:
        return None

    try:
        with warnings.catch_warnings():
            warnings.simplefilter("error", Image.DecompressionBombWarning)
            with Image.open(BytesIO(decoded), formats=list(ALLOWED_IMAGE_FORMATS)) as image:
                if image.format not in ALLOWED_IMAGE_FORMATS:
                    return None

                width, height = image.size
                if (
                    width <= 0
                    or height <= 0
                    or width > MAX_IMAGE_WIDTH
                    or height > MAX_IMAGE_HEIGHT
                    or (width * height) > MAX_IMAGE_PIXELS
                ):
                    return None

                normalized = ImageOps.exif_transpose(image)
                if normalized.mode in ("RGBA", "LA") or (
                    normalized.mode == "P" and "transparency" in normalized.info
                ):
                    rgba = normalized.convert("RGBA")
                    background = Image.new("RGB", rgba.size, (255, 255, 255))
                    background.paste(rgba, mask=rgba.split()[3])
                    rgb_image = background
                elif normalized.mode != "RGB":
                    rgb_image = normalized.convert("RGB")
                else:
                    rgb_image = normalized.copy()

                rgb_image.thumbnail(THUMBNAIL_SIZE, Image.Resampling.LANCZOS)
                output = BytesIO()
                rgb_image.save(
                    output,
                    format="JPEG",
                    quality=THUMBNAIL_QUALITY,
                    optimize=True,
                )
                return base64.b64encode(output.getvalue()).decode("ascii")
    except (
        Image.DecompressionBombError,
        Image.DecompressionBombWarning,
        UnidentifiedImageError,
        OSError,
        ValueError,
    ):
        return None
