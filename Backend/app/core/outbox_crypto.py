import base64
import binascii
import json
import os
import re

from cryptography.exceptions import InvalidTag
from cryptography.hazmat.primitives.ciphers.aead import AESGCM

from app.core.config import settings

_NONCE_BYTES = 12
_KEY_ID_RE = re.compile(r"^[A-Za-z0-9._-]{1,32}$")


class OutboxCryptoError(Exception):
    """Base fail-closed error for Outbox encryption/decryption."""


class OutboxKeyUnavailableError(OutboxCryptoError):
    """Key is missing, misconfigured, or rotated out (payload remains recoverable)."""


class OutboxPayloadCorruptError(OutboxCryptoError):
    """Payload is malformed, truncated, or failed AEAD authentication."""


def _validate_key_id(key_id: str, label: str) -> str:
    cleaned = (key_id or "").strip()
    if not _KEY_ID_RE.match(cleaned):
        raise OutboxKeyUnavailableError(f"Malformed key_id in {label}")
    return cleaned


def _decode_key(raw_key: str, label: str) -> bytes:
    if not raw_key or not raw_key.strip():
        raise OutboxKeyUnavailableError(f"Missing encryption key: {label}")
    if raw_key.strip() == settings.jwt_secret_key.strip():
        raise OutboxKeyUnavailableError("Outbox encryption key must not match JWT secret")
    try:
        decoded = base64.b64decode(raw_key.strip(), validate=True)
    except (binascii.Error, ValueError) as exc:
        raise OutboxKeyUnavailableError(f"Invalid base64 encryption key: {label}") from exc
    if len(decoded) != 32:
        raise OutboxKeyUnavailableError(f"Encryption key {label} must be 32 bytes")
    return decoded


def _keyring() -> tuple[str, dict[str, bytes]]:
    active_id = _validate_key_id(settings.outbox_encryption_key_id, "OUTBOX_ENCRYPTION_KEY_ID")
    keys: dict[str, bytes] = {
        active_id: _decode_key(settings.outbox_encryption_key, "OUTBOX_ENCRYPTION_KEY")
    }
    raw_prev = settings.outbox_previous_encryption_keys.strip()
    if raw_prev:
        for entry in raw_prev.split(","):
            entry = entry.strip()
            if not entry:
                continue
            if ":" not in entry:
                raise OutboxKeyUnavailableError("Invalid OUTBOX_PREVIOUS_ENCRYPTION_KEYS entry")
            raw_id, key_b64 = entry.split(":", 1)
            key_id = _validate_key_id(raw_id, "OUTBOX_PREVIOUS_ENCRYPTION_KEYS")
            if key_id == active_id:
                raise OutboxKeyUnavailableError(
                    f"Key id '{key_id}' collides with active OUTBOX_ENCRYPTION_KEY_ID"
                )
            if key_id in keys:
                raise OutboxKeyUnavailableError(
                    f"Duplicate key id '{key_id}' in OUTBOX_PREVIOUS_ENCRYPTION_KEYS"
                )
            keys[key_id] = _decode_key(key_b64, f"previous:{key_id}")
    return active_id, keys


def _build_aad(
    *,
    entity_type: str,
    entity_id: int,
    delivery_generation: int,
    event_type: str,
    key_id: str,
) -> bytes:
    return f"{entity_type}:{entity_id}:{delivery_generation}:{event_type}:{key_id}".encode(
        "utf-8"
    )


def encrypt_outbox_payload(
    payload: dict,
    *,
    entity_type: str,
    entity_id: int,
    delivery_generation: int,
    event_type: str,
) -> tuple[str, str]:
    key_id, keys = _keyring()
    key = keys[key_id]
    nonce = os.urandom(_NONCE_BYTES)
    aad = _build_aad(
        entity_type=entity_type,
        entity_id=entity_id,
        delivery_generation=delivery_generation,
        event_type=event_type,
        key_id=key_id,
    )
    plaintext = json.dumps(payload, separators=(",", ":"), ensure_ascii=False).encode(
        "utf-8"
    )
    ciphertext = AESGCM(key).encrypt(nonce, plaintext, aad)
    blob = base64.b64encode(nonce + ciphertext).decode("ascii")
    return key_id, blob


def decrypt_outbox_payload(
    encrypted_blob: str,
    *,
    key_id: str | None,
    entity_type: str,
    entity_id: int,
    delivery_generation: int,
    event_type: str,
) -> dict:
    if not encrypted_blob or not key_id:
        raise OutboxPayloadCorruptError("Missing encrypted payload or key_id")

    _, keys = _keyring()
    key = keys.get(key_id)
    if key is None:
        raise OutboxKeyUnavailableError(f"Outbox encryption key_id '{key_id}' not available")

    try:
        raw = base64.b64decode(encrypted_blob.strip(), validate=True)
    except (binascii.Error, ValueError) as exc:
        raise OutboxPayloadCorruptError("Corrupt base64 outbox payload") from exc

    if len(raw) <= _NONCE_BYTES:
        raise OutboxPayloadCorruptError("Truncated outbox payload")

    nonce = raw[:_NONCE_BYTES]
    ciphertext = raw[_NONCE_BYTES:]
    aad = _build_aad(
        entity_type=entity_type,
        entity_id=entity_id,
        delivery_generation=delivery_generation,
        event_type=event_type,
        key_id=key_id,
    )
    try:
        plaintext = AESGCM(key).decrypt(nonce, ciphertext, aad)
        data = json.loads(plaintext.decode("utf-8"))
    except (InvalidTag, ValueError, UnicodeDecodeError) as exc:
        raise OutboxPayloadCorruptError("Outbox payload authentication or decoding failed") from exc

    if not isinstance(data, dict):
        raise OutboxPayloadCorruptError("Outbox payload must be a JSON object")
    return data
