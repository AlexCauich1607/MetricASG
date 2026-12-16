import base64
from io import BytesIO
from uuid import uuid4

from PIL import Image

from app.core.photo_thumbnail import THUMBNAIL_SIZE, build_profile_photo_thumbnail
from app.core.roles import CompanyRole, UserRole
from app.main import app
from app.models.company_membership_model import (
    CompanyMembership,
    CompanyMembershipStatus,
)
from app.models.company_model import Company
from app.models.user_model import User
from app.services.token_service import get_current_user


def _make_png_base64(width: int = 320, height: int = 240) -> str:
    image = Image.new("RGBA", (width, height), (30, 90, 180, 200))
    buf = BytesIO()
    image.save(buf, format="PNG")
    return base64.b64encode(buf.getvalue()).decode("ascii")


def test_build_profile_photo_thumbnail_valid_and_fallback():
    raw_png = _make_png_base64(400, 300)
    thumb_b64 = build_profile_photo_thumbnail(raw_png)
    assert thumb_b64 is not None

    decoded = base64.b64decode(thumb_b64)
    with Image.open(BytesIO(decoded)) as thumb:
        assert thumb.format == "JPEG"
        assert thumb.width <= THUMBNAIL_SIZE[0]
        assert thumb.height <= THUMBNAIL_SIZE[1]

    # Data URI prefix is also supported.
    assert build_profile_photo_thumbnail(f"data:image/png;base64,{raw_png}") is not None

    # Invalid / absent / corrupt inputs safely fall back to None.
    assert build_profile_photo_thumbnail(None) is None
    assert build_profile_photo_thumbnail("") is None
    assert build_profile_photo_thumbnail("not-valid-base64!!!") is None
    assert build_profile_photo_thumbnail(base64.b64encode(b"not-an-image").decode("ascii")) is None


def test_build_profile_photo_thumbnail_rejects_excessive_dimensions_and_bombs():
    initial_global_max = Image.MAX_IMAGE_PIXELS

    # 4097x64 exceeds MAX_IMAGE_WIDTH while compressing to a tiny PNG.
    wide_png = _make_png_base64(4097, 64)
    assert len(wide_png) < 50_000
    assert build_profile_photo_thumbnail(wide_png) is None

    # 4096x4096 = 16,777,216 pixels exceeds MAX_IMAGE_PIXELS (16,000,000) despite tiny compressed size.
    bomb_png = _make_png_base64(4096, 4096)
    assert len(bomb_png) < 128 * 1024
    assert build_profile_photo_thumbnail(bomb_png) is None

    # Unsupported format (BMP) is rejected.
    bmp_image = Image.new("RGB", (64, 64), (10, 20, 30))
    bmp_buf = BytesIO()
    bmp_image.save(bmp_buf, format="BMP")
    bmp_b64 = base64.b64encode(bmp_buf.getvalue()).decode("ascii")
    assert build_profile_photo_thumbnail(bmp_b64) is None

    # Global Pillow MAX_IMAGE_PIXELS was never mutated.
    assert Image.MAX_IMAGE_PIXELS == initial_global_max


def test_company_members_include_thumbnail_and_block_cross_company_access(
    client,
    db_session,
):
    suffix = uuid4().hex
    valid_photo = _make_png_base64(256, 256)

    member_with_photo = User(
        name="Ana",
        lastname="Perez",
        email=f"ana-{suffix}@test.local",
        password="hash",
        role=UserRole.USER,
        active=True,
        profile_photo=valid_photo,
    )
    member_invalid_photo = User(
        name="Luis",
        lastname="Gomez",
        email=f"luis-{suffix}@test.local",
        password="hash",
        role=UserRole.USER,
        active=True,
        profile_photo="corrupt-data",
    )
    outsider = User(
        name="Eva",
        lastname="Cruz",
        email=f"eva-{suffix}@test.local",
        password="hash",
        role=UserRole.USER,
        active=True,
    )
    db_session.add_all([member_with_photo, member_invalid_photo, outsider])
    db_session.flush()

    company_a = Company(name=f"CompA-{suffix}", active=True)
    company_b = Company(name=f"CompB-{suffix}", active=True)
    db_session.add_all([company_a, company_b])
    db_session.flush()

    db_session.add_all([
        CompanyMembership(
            user_id=member_with_photo.id,
            company_id=company_a.id,
            role=CompanyRole.COMPANY_ADMIN,
            status=CompanyMembershipStatus.ACTIVE,
        ),
        CompanyMembership(
            user_id=member_invalid_photo.id,
            company_id=company_a.id,
            role=CompanyRole.COLLABORATOR,
            status=CompanyMembershipStatus.ACTIVE,
        ),
        CompanyMembership(
            user_id=outsider.id,
            company_id=company_b.id,
            role=CompanyRole.COMPANY_ADMIN,
            status=CompanyMembershipStatus.ACTIVE,
        ),
    ])
    db_session.flush()

    # Unauthenticated request is rejected.
    assert client.get(f"/api/companies/{company_a.id}/members").status_code == 401

    # Cross-company user cannot read company A members or thumbnails.
    app.dependency_overrides[get_current_user] = lambda: outsider
    assert client.get(f"/api/companies/{company_a.id}/members").status_code == 403

    # Authorized company member receives bounded thumbnail and fallback None.
    app.dependency_overrides[get_current_user] = lambda: member_with_photo
    resp = client.get(f"/api/companies/{company_a.id}/members")
    assert resp.status_code == 200, resp.text
    rows = {row["user_id"]: row for row in resp.json()}
    assert "profile_photo" not in rows[member_with_photo.id]
    thumb = rows[member_with_photo.id]["profile_photo_thumbnail"]
    assert thumb is not None and len(thumb) < len(valid_photo)
    assert rows[member_invalid_photo.id]["profile_photo_thumbnail"] is None


def test_admin_directory_includes_thumbnail_without_raw_photo(client, db_session):
    suffix = uuid4().hex
    raw_photo = _make_png_base64(300, 300)

    admin = User(
        name="Admin",
        email=f"admin-photo-{suffix}@test.local",
        password="hash",
        role=UserRole.ADMIN,
        active=True,
        profile_photo=raw_photo,
    )
    db_session.add(admin)
    db_session.flush()

    app.dependency_overrides[get_current_user] = lambda: admin
    resp = client.get("/api/admin/users/directory", params={"search": admin.email})
    assert resp.status_code == 200, resp.text
    users = resp.json()["users"]
    assert len(users) == 1
    assert "profile_photo" not in users[0]
    assert "password" not in users[0]
    assert users[0]["profile_photo_thumbnail"] is not None
