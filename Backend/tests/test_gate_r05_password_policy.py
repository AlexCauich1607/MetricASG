import pytest
from app.core.password_policy import validate_new_password, ensure_valid_new_password
from fastapi import HTTPException


@pytest.mark.parametrize("password", ["Ab1!áéíó", "Áé١🔐abcd", " Ab1!" + "á" * 66 + " ", "Á1!" + "ñ" * 69])
def test_composition_preserves_exact_password(password):
    assert validate_new_password(password) == password


@pytest.mark.parametrize("password", ["Ab1!abc", "Ab1!" + "a" * 69, "lower123!", "UPPER123!", "NoNumber!", "NoSymbol123 ", "12345678", "NoSymbol123\u0301"])
def test_composition_rejects_invalid_new_password(password):
    with pytest.raises(HTTPException) as error:
        ensure_valid_new_password(password)
    assert error.value.status_code == 422
