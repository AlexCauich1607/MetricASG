from unicodedata import category

from fastapi import HTTPException

PASSWORD_MIN_LENGTH = 8
PASSWORD_MAX_LENGTH = 72


def validate_new_password(password: str) -> str:
    """Validate a new password against the Backend composition and length policy without silent transforms."""
    if not isinstance(password, str):
        raise ValueError("Password must be a string")

    code_points = len(password)
    if code_points < PASSWORD_MIN_LENGTH or code_points > PASSWORD_MAX_LENGTH:
        raise ValueError(
            f"Password must be between {PASSWORD_MIN_LENGTH} and {PASSWORD_MAX_LENGTH} characters"
        )
    categories = {category(char) for char in password}
    if not ("Lu" in categories and "Ll" in categories and "Nd" in categories
            and any(kind.startswith(("P", "S")) for kind in categories)):
        raise ValueError("Password must include uppercase, lowercase, a digit and a special character")
    return password


def ensure_valid_new_password(password: object) -> str:
    """Enforce new-password policy at service boundaries, raising HTTP 422 on violation."""
    try:
        return validate_new_password(password)  # type: ignore[arg-type]
    except ValueError as exc:
        raise HTTPException(status_code=422, detail=str(exc)) from exc
