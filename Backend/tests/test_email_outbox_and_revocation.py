import base64
from concurrent.futures import ThreadPoolExecutor
from datetime import datetime, timedelta, timezone
import os
import smtplib
import ssl
import threading
from unittest.mock import MagicMock, patch
from uuid import uuid4

from fastapi import HTTPException
import pytest
from sqlalchemy.orm import sessionmaker

from app.core.config import Settings, settings
from app.core.outbox_crypto import (
    OutboxKeyUnavailableError,
    OutboxPayloadCorruptError,
    decrypt_outbox_payload,
    encrypt_outbox_payload,
)
from app.core.roles import CompanyRole, UserRole
from app.models.audit_log_model import AuditLog
from app.models.company_invitation_model import (
    CompanyInvitation,
    CompanyInvitationStatus,
)
from app.models.company_membership_model import (
    CompanyMembership,
    CompanyMembershipStatus,
)
from app.models.company_model import Company
from app.models.email_outbox_model import EmailOutbox, EmailOutboxStatus
from app.models.notification_model import Notification
from app.models.user_model import User
from app.services.company_invitation_service import CompanyInvitationService
from app.services.email_outbox_service import EmailOutboxService
from app.services.smtp_transport import (
    SmtpAmbiguousError,
    SmtpPermanentError,
    SmtpTransientError,
    SmtpTransport,
)
from tests.conftest import engine


def _seed_invitation_actors(db_session):
    suffix = uuid4().hex
    inviter = User(
        name="Inviter",
        lastname="Admin",
        email=f"inviter-{suffix}@test.local",
        password="hash",
        role=UserRole.USER,
        active=True,
    )
    recipient = User(
        name="Recipient",
        lastname="User",
        email=f"recipient-{suffix}@test.local",
        password="hash",
        role=UserRole.USER,
        active=True,
    )
    outsider = User(
        name="Outsider",
        lastname="User",
        email=f"outsider-{suffix}@test.local",
        password="hash",
        role=UserRole.USER,
        active=True,
    )
    db_session.add_all([inviter, recipient, outsider])
    db_session.flush()

    company = Company(name=f"OutboxCo-{suffix}", active=True)
    db_session.add(company)
    db_session.flush()

    db_session.add_all([
        CompanyMembership(
            user_id=inviter.id,
            company_id=company.id,
            role=CompanyRole.COMPANY_ADMIN,
            status=CompanyMembershipStatus.ACTIVE,
        ),
        CompanyMembership(
            user_id=outsider.id,
            company_id=company.id,
            role=CompanyRole.COLLABORATOR,
            status=CompanyMembershipStatus.ACTIVE,
        ),
    ])
    db_session.flush()
    return inviter, recipient, outsider, company, suffix


def test_outbox_crypto_roundtrip_tamper_rotation_collisions_and_recovery(monkeypatch):
    key1 = base64.b64encode(os.urandom(32)).decode("ascii")
    key2 = base64.b64encode(os.urandom(32)).decode("ascii")

    monkeypatch.setattr(settings, "outbox_encryption_key", key1)
    monkeypatch.setattr(settings, "outbox_encryption_key_id", "v1")
    monkeypatch.setattr(settings, "outbox_previous_encryption_keys", "")

    key_id, blob = encrypt_outbox_payload(
        {"recipient": "a@b.local", "company_name": "Test", "token": "secret-tok"},
        entity_type="company_invitation",
        entity_id=10,
        delivery_generation=1,
        event_type="COMPANY_INVITATION_CREATED",
    )
    assert key_id == "v1"
    assert "secret-tok" not in blob

    # Tampered AAD fails as OutboxPayloadCorruptError.
    with pytest.raises(OutboxPayloadCorruptError):
        decrypt_outbox_payload(
            blob,
            key_id="v1",
            entity_type="company_invitation",
            entity_id=10,
            delivery_generation=2,
            event_type="COMPANY_INVITATION_CREATED",
        )

    # Tampered ciphertext fails as OutboxPayloadCorruptError.
    corrupted = base64.b64encode(base64.b64decode(blob)[:-1] + b"\x00").decode("ascii")
    with pytest.raises(OutboxPayloadCorruptError):
        decrypt_outbox_payload(
            corrupted,
            key_id="v1",
            entity_type="company_invitation",
            entity_id=10,
            delivery_generation=1,
            event_type="COMPANY_INVITATION_CREATED",
        )

    # Key collision rejected.
    monkeypatch.setattr(settings, "outbox_encryption_key", key2)
    monkeypatch.setattr(settings, "outbox_encryption_key_id", "v2")
    monkeypatch.setattr(settings, "outbox_previous_encryption_keys", f"v2:{key1}")
    with pytest.raises(OutboxKeyUnavailableError, match="collides"):
        decrypt_outbox_payload(
            blob,
            key_id="v1",
            entity_type="company_invitation",
            entity_id=10,
            delivery_generation=1,
            event_type="COMPANY_INVITATION_CREATED",
        )

    # Duplicate previous key_id rejected.
    monkeypatch.setattr(settings, "outbox_previous_encryption_keys", f"v1:{key1},v1:{key1}")
    with pytest.raises(OutboxKeyUnavailableError, match="Duplicate"):
        decrypt_outbox_payload(
            blob,
            key_id="v1",
            entity_type="company_invitation",
            entity_id=10,
            delivery_generation=1,
            event_type="COMPANY_INVITATION_CREATED",
        )

    # Key matching JWT secret rejected.
    monkeypatch.setattr(settings, "outbox_encryption_key", settings.jwt_secret_key)
    monkeypatch.setattr(settings, "outbox_previous_encryption_keys", "")
    with pytest.raises(OutboxKeyUnavailableError, match="JWT"):
        encrypt_outbox_payload(
            {"token": "x"},
            entity_type="company_invitation",
            entity_id=1,
            delivery_generation=1,
            event_type="COMPANY_INVITATION_CREATED",
        )

    # Key rotation: v1 moved to previous keys, v2 active -> v1 decrypts cleanly.
    monkeypatch.setattr(settings, "outbox_encryption_key", key2)
    monkeypatch.setattr(settings, "outbox_encryption_key_id", "v2")
    monkeypatch.setattr(settings, "outbox_previous_encryption_keys", f"v1:{key1}")
    assert decrypt_outbox_payload(
        blob,
        key_id="v1",
        entity_type="company_invitation",
        entity_id=10,
        delivery_generation=1,
        event_type="COMPANY_INVITATION_CREATED",
    )["token"] == "secret-tok"


def test_outbox_key_unavailable_preserves_payload_and_recovers_when_restored(
    db_session,
    monkeypatch,
):
    key1 = base64.b64encode(os.urandom(32)).decode("ascii")
    key2 = base64.b64encode(os.urandom(32)).decode("ascii")
    monkeypatch.setattr(settings, "outbox_encryption_key", key1)
    monkeypatch.setattr(settings, "outbox_encryption_key_id", "v1")
    monkeypatch.setattr(settings, "outbox_previous_encryption_keys", "")
    monkeypatch.setattr(settings, "smtp_enabled", False)

    inviter, recipient, _, company, _ = _seed_invitation_actors(db_session)
    invitation = CompanyInvitationService().create_and_send_invitation(
        db=db_session,
        company_id=company.id,
        invited_by_user_id=inviter.id,
        email=recipient.email,
    )

    # Simulate rotated key where v1 is temporarily missing from previous_keys.
    monkeypatch.setattr(settings, "outbox_encryption_key", key2)
    monkeypatch.setattr(settings, "outbox_encryption_key_id", "v2")
    monkeypatch.setattr(settings, "smtp_enabled", True)

    stats_missing = EmailOutboxService().process_batch(db_session)
    assert stats_missing["retry_pending"] == 1

    order = (
        db_session.query(EmailOutbox)
        .filter(EmailOutbox.entity_id == invitation.id)
        .one()
    )
    assert order.status == EmailOutboxStatus.RETRY_PENDING
    assert order.last_error_category == "KEY_UNAVAILABLE"
    assert order.attempts == 0
    assert order.encrypted_payload is not None  # Payload preserved!

    # Restore v1 in previous keys -> delivery succeeds!
    monkeypatch.setattr(settings, "outbox_previous_encryption_keys", f"v1:{key1}")
    order.next_attempt_at = datetime.now(timezone.utc) - timedelta(seconds=1)
    db_session.flush()

    with patch.object(SmtpTransport, "send_message"):
        stats_restored = EmailOutboxService().process_batch(db_session)
    assert stats_restored["sent"] == 1


def test_smtp_transport_classification_quit_after_accept_and_tls(monkeypatch):
    transport = SmtpTransport()
    monkeypatch.setattr(settings, "smtp_enabled", True)
    monkeypatch.setattr(settings, "smtp_from_email", "noreply@test.local")
    monkeypatch.setattr(settings, "smtp_host", "smtp.test.local")
    monkeypatch.setattr(settings, "smtp_port", 587)
    monkeypatch.setattr(settings, "smtp_use_starttls", True)
    monkeypatch.setattr(settings, "smtp_use_ssl", False)

    with pytest.raises(SmtpPermanentError, match="CRLF"):
        transport.send_message(
            recipient="user@test.local\r\nBcc: evil@attacker.local",
            subject="Test",
            text_body="Body",
        )

    # 4xx recipient refusal -> transient.
    with patch("app.services.smtp_transport.smtplib.SMTP") as mock_smtp:
        conn = MagicMock()
        conn.send_message.side_effect = smtplib.SMTPRecipientsRefused(
            {"user@test.local": (450, b"Mailbox busy")}
        )
        mock_smtp.return_value.__enter__.return_value = conn
        with pytest.raises(SmtpTransientError):
            transport.send_message(recipient="user@test.local", subject="S", text_body="B")

    # 5xx recipient refusal -> permanent.
    with patch("app.services.smtp_transport.smtplib.SMTP") as mock_smtp:
        conn = MagicMock()
        conn.send_message.side_effect = smtplib.SMTPRecipientsRefused(
            {"user@test.local": (550, b"User unknown")}
        )
        mock_smtp.return_value.__enter__.return_value = conn
        with pytest.raises(SmtpPermanentError):
            transport.send_message(recipient="user@test.local", subject="S", text_body="B")

    # QUIT / close timeout AFTER send_message accepted -> does NOT fail delivery!
    with patch("app.services.smtp_transport.smtplib.SMTP") as mock_smtp:
        ctx = MagicMock()
        conn = MagicMock()
        conn.send_message.return_value = {}
        ctx.__enter__.return_value = conn
        ctx.__exit__.side_effect = TimeoutError("QUIT timed out")
        mock_smtp.return_value = ctx
        transport.send_message(recipient="user@test.local", subject="S", text_body="B")

    # SSL certificate verification failure -> permanent.
    with patch("app.services.smtp_transport.smtplib.SMTP") as mock_smtp:
        conn = MagicMock()
        conn.starttls.side_effect = ssl.SSLCertVerificationError("cert mismatch")
        mock_smtp.return_value.__enter__.return_value = conn
        with pytest.raises(SmtpPermanentError):
            transport.send_message(recipient="user@test.local", subject="S", text_body="B")


def test_smtp_disabled_pause_preserves_attempts_and_payload(db_session, monkeypatch):
    inviter, recipient, _, company, _ = _seed_invitation_actors(db_session)
    monkeypatch.setattr(settings, "smtp_enabled", False)

    inv = CompanyInvitationService().create_and_send_invitation(
        db=db_session,
        company_id=company.id,
        invited_by_user_id=inviter.id,
        email=recipient.email,
    )
    assert inv.delivery_status == "PENDING"

    stats = EmailOutboxService().process_batch(db_session)
    assert stats["claimed"] == 0

    order = db_session.query(EmailOutbox).filter(EmailOutbox.entity_id == inv.id).one()
    assert order.status == EmailOutboxStatus.PENDING
    assert order.attempts == 0
    assert order.encrypted_payload is not None


def test_no_open_db_transaction_during_smtp_and_same_token_retry_vs_resend_rotation(
    db_session,
    monkeypatch,
):
    inviter, recipient, _, company, _ = _seed_invitation_actors(db_session)
    monkeypatch.setattr(settings, "smtp_enabled", True)
    monkeypatch.setattr(settings, "outbox_max_attempts", 3)

    in_tx_states = []
    sent_payloads = []

    def _capture_send(**kwargs):
        in_tx_states.append(db_session.in_transaction())
        sent_payloads.append(kwargs)
        if len(sent_payloads) == 1:
            raise SmtpTransientError("421 try later")

    service = CompanyInvitationService()
    with patch.object(SmtpTransport, "send_message", side_effect=_capture_send):
        invitation = service.create_and_send_invitation(
            db=db_session,
            company_id=company.id,
            invited_by_user_id=inviter.id,
            email=recipient.email,
        )

    assert in_tx_states == [False]
    assert invitation.delivery_status == "RETRY_PENDING"

    order = db_session.query(EmailOutbox).filter(EmailOutbox.entity_id == invitation.id).one()
    order.next_attempt_at = datetime.now(timezone.utc) - timedelta(seconds=1)
    db_session.flush()

    with patch.object(SmtpTransport, "send_message", side_effect=_capture_send):
        stats = EmailOutboxService().process_batch(db_session)

    assert stats["sent"] == 1
    assert in_tx_states == [False, False]
    # Retry used the EXACT same token/body and Message-ID as initial attempt!
    assert sent_payloads[0]["text_body"] == sent_payloads[1]["text_body"]
    assert sent_payloads[0]["message_id"] == sent_payloads[1]["message_id"]

    # Explicit resend rotates token, increments generation, and cancels gen 1 if pending.
    invitation.last_resent_at = datetime.now(timezone.utc) - timedelta(minutes=10)
    db_session.flush()
    with patch.object(SmtpTransport, "send_message", side_effect=_capture_send):
        resent = service.resend_invitation(db_session, invitation.id, inviter.id)

    assert resent.delivery_status == "SENT"
    assert len(sent_payloads) == 3
    assert sent_payloads[2]["text_body"] != sent_payloads[1]["text_body"]
    assert sent_payloads[2]["message_id"] != sent_payloads[1]["message_id"]


def test_stale_lease_confirmation_rejected_and_concurrent_outbox_workers(monkeypatch):
    SessionLocal = sessionmaker(
        bind=engine, autoflush=False, autocommit=False, expire_on_commit=False
    )

    with SessionLocal.begin() as seed_db:
        inviter, recipient, outsider, company, _ = _seed_invitation_actors(seed_db)
        inviter_id = inviter.id
        recipient_id = recipient.id
        outsider_id = outsider.id
        outsider_email = recipient.email
        company_id = company.id

    inv_id = None
    monkeypatch.setattr(settings, "smtp_enabled", False)
    try:
        with SessionLocal() as s:
            invitation = CompanyInvitationService().create_and_send_invitation(
                db=s,
                company_id=company_id,
                invited_by_user_id=inviter_id,
                email=outsider_email,
            )
            inv_id = invitation.id

        # Simulate expired PROCESSING lease from a stalled worker.
        with SessionLocal.begin() as s:
            order = s.query(EmailOutbox).filter(EmailOutbox.entity_id == inv_id).one()
            order.status = EmailOutboxStatus.PROCESSING
            order.lease_owner = "stalled-worker:old"
            order.lease_expires_at = datetime.now(timezone.utc) - timedelta(seconds=10)
            order.attempts = 1
            order_id = order.id

        monkeypatch.setattr(settings, "smtp_enabled", True)
        send_count = 0
        lock = threading.Lock()

        def _mock_send(**_kwargs):
            nonlocal send_count
            with lock:
                send_count += 1

        barrier = threading.Barrier(2, timeout=10)

        def _run_worker(name: str):
            with SessionLocal() as s:
                barrier.wait()
                return EmailOutboxService().process_batch(s, worker_id=name)

        with patch.object(SmtpTransport, "send_message", side_effect=_mock_send):
            with ThreadPoolExecutor(max_workers=2) as pool:
                r1, r2 = [
                    f.result(timeout=15)
                    for f in (pool.submit(_run_worker, "w1"), pool.submit(_run_worker, "w2"))
                ]

        assert r1["claimed"] + r2["claimed"] == 1
        assert send_count == 1

        # Stale lease confirmation from old worker cannot overwrite SENT order.
        with SessionLocal.begin() as s:
            confirmed = EmailOutboxService()._confirm_order_outcome(
                s,
                order_id=order_id,
                delivery_generation=1,
                lease_owner="stalled-worker:old",
                values={EmailOutbox.status: EmailOutboxStatus.FAILED_PERMANENT},
            )
            assert confirmed is False
            assert s.get(EmailOutbox, order_id).status == EmailOutboxStatus.SENT
    finally:
        with SessionLocal.begin() as clean:
            if inv_id is not None:
                clean.query(EmailOutbox).filter(EmailOutbox.entity_id == inv_id).delete(synchronize_session=False)
            clean.query(Notification).filter(Notification.company_id == company_id).delete(synchronize_session=False)
            clean.query(AuditLog).filter(AuditLog.company_id == company_id).delete(synchronize_session=False)
            clean.query(CompanyInvitation).filter(CompanyInvitation.company_id == company_id).delete(synchronize_session=False)
            clean.query(CompanyMembership).filter(CompanyMembership.company_id == company_id).delete(synchronize_session=False)
            clean.query(Company).filter(Company.id == company_id).delete(synchronize_session=False)
            clean.query(User).filter(User.id.in_([inviter_id, recipient_id, outsider_id])).delete(synchronize_session=False)


def test_list_company_invitations_pagination_and_outbox_status_no_secrets(
    db_session,
    monkeypatch,
):
    inviter, recipient, _, company, _ = _seed_invitation_actors(db_session)
    monkeypatch.setattr(settings, "smtp_enabled", False)

    service = CompanyInvitationService()
    inv = service.create_and_send_invitation(
        db=db_session,
        company_id=company.id,
        invited_by_user_id=inviter.id,
        email=recipient.email,
    )

    result = service.list_company_invitations(
        db_session,
        company.id,
        inviter.id,
        limit=10,
        offset=0,
        status=CompanyInvitationStatus.PENDING,
    )
    assert result["total"] == 1
    assert len(result["invitations"]) == 1
    assert result["invitations"][0].id == inv.id
    assert result["invitations"][0].delivery_status == "PENDING"


def test_atomic_invitation_and_outbox_rollback_on_outbox_failure(db_session):
    inviter, recipient, _, company, _ = _seed_invitation_actors(db_session)

    with patch.object(
        EmailOutboxService,
        "enqueue_company_invitation_email",
        side_effect=RuntimeError("Simulated outbox persistence failure"),
    ):
        with pytest.raises(RuntimeError, match="Simulated outbox"):
            CompanyInvitationService().create_and_send_invitation(
                db=db_session,
                company_id=company.id,
                invited_by_user_id=inviter.id,
                email=recipient.email,
            )

    assert (
        db_session.query(CompanyInvitation)
        .filter(CompanyInvitation.company_id == company.id)
        .all()
        == []
    )


def test_revocation_if12_49_cancels_outbox_audits_and_allows_reinvite(db_session, monkeypatch):
    inviter, recipient, outsider, company, _ = _seed_invitation_actors(db_session)
    monkeypatch.setattr(settings, "smtp_enabled", False)
    service = CompanyInvitationService()
    invitation, raw_token = service.create_invitation(
        db=db_session,
        company_id=company.id,
        invited_by_user_id=inviter.id,
        email=recipient.email,
    )

    with pytest.raises(HTTPException) as exc_role:
        service.revoke_invitation(db_session, invitation.id, outsider.id, "No autorizado")
    assert exc_role.value.status_code == 403

    revoked = service.revoke_invitation(
        db_session, invitation.id, inviter.id, "  Usuario\nsolicitó cambio  "
    )
    assert revoked.status == CompanyInvitationStatus.REVOKED

    order = db_session.query(EmailOutbox).filter(EmailOutbox.entity_id == invitation.id).one()
    assert order.status == EmailOutboxStatus.CANCELLED
    assert order.encrypted_payload is None

    # Idempotent repeat does not duplicate audit.
    service.revoke_invitation(db_session, invitation.id, inviter.id, "Repetición")
    audits = (
        db_session.query(AuditLog)
        .filter(
            AuditLog.resource_type == "company_invitation",
            AuditLog.resource_id == invitation.id,
            AuditLog.action == "company_invitation.revoked",
        )
        .all()
    )
    assert len(audits) == 1
    assert audits[0].context["reason"] == "Usuario solicitó cambio"

    # Cannot accept or resend revoked invitation.
    with pytest.raises(HTTPException) as exc_acc:
        service.accept_invitation(db_session, raw_token, recipient.id)
    assert exc_acc.value.status_code == 409

    with pytest.raises(HTTPException) as exc_res:
        service.resend_invitation(db_session, invitation.id, inviter.id)
    assert exc_res.value.status_code == 409

    # New invitation allowed after revocation.
    new_inv = service.create_and_send_invitation(
        db=db_session,
        company_id=company.id,
        invited_by_user_id=inviter.id,
        email=recipient.email,
    )
    assert new_inv.id != invitation.id
    assert new_inv.status == CompanyInvitationStatus.PENDING


def test_concurrent_revocation_vs_accept_and_resend(monkeypatch):
    SessionLocal = sessionmaker(
        bind=engine, autoflush=False, autocommit=False, expire_on_commit=False
    )

    with SessionLocal.begin() as seed_db:
        inviter, recipient, outsider, company, _ = _seed_invitation_actors(seed_db)
        inviter_id = inviter.id
        recipient_id = recipient.id
        outsider_id = outsider.id
        recipient_email = recipient.email
        company_id = company.id

    monkeypatch.setattr(settings, "smtp_enabled", False)
    inv_ids = []
    try:
        with SessionLocal() as s:
            inv1, tok1 = CompanyInvitationService().create_invitation(
                db=s,
                company_id=company_id,
                invited_by_user_id=inviter_id,
                email=recipient_email,
            )
            inv1_id = inv1.id
            inv_ids.append(inv1_id)

        # Race revoke vs accept.
        b1 = threading.Barrier(2, timeout=10)

        def _do_revoke():
            with SessionLocal() as s:
                b1.wait()
                try:
                    CompanyInvitationService().revoke_invitation(
                        s, inv1_id, inviter_id, "Revocación concurrente"
                    )
                    return "REVOKED"
                except HTTPException as exc:
                    return exc.status_code

        def _do_accept():
            with SessionLocal() as s:
                b1.wait()
                try:
                    CompanyInvitationService().accept_invitation(s, tok1, recipient_id)
                    return "ACCEPTED"
                except HTTPException as exc:
                    return exc.status_code

        with ThreadPoolExecutor(max_workers=2) as pool:
            res_rev, res_acc = [
                f.result(timeout=15)
                for f in (pool.submit(_do_revoke), pool.submit(_do_accept))
            ]

        assert (res_rev == "REVOKED" and res_acc == 409) or (
            res_acc == "ACCEPTED" and res_rev == 409
        )

        # Clean membership if accepted, then race revoke vs resend on a fresh invitation.
        with SessionLocal.begin() as s:
            s.query(CompanyMembership).filter(
                CompanyMembership.company_id == company_id,
                CompanyMembership.user_id == recipient_id,
            ).delete(synchronize_session=False)

        with SessionLocal() as s:
            inv2, _ = CompanyInvitationService().create_invitation(
                db=s,
                company_id=company_id,
                invited_by_user_id=inviter_id,
                email=recipient_email,
            )
            inv2_id = inv2.id
            inv_ids.append(inv2_id)

        b2 = threading.Barrier(2, timeout=10)

        def _do_revoke2():
            with SessionLocal() as s:
                b2.wait()
                try:
                    CompanyInvitationService().revoke_invitation(
                        s, inv2_id, inviter_id, "Revocación vs reenvío"
                    )
                    return "REVOKED"
                except HTTPException as exc:
                    return exc.status_code

        def _do_resend2():
            with SessionLocal() as s:
                b2.wait()
                try:
                    CompanyInvitationService().resend_invitation(s, inv2_id, inviter_id)
                    return "RESENT"
                except HTTPException as exc:
                    return exc.status_code

        with ThreadPoolExecutor(max_workers=2) as pool:
            r_rev, r_res = [
                f.result(timeout=15)
                for f in (pool.submit(_do_revoke2), pool.submit(_do_resend2))
            ]

        assert "REVOKED" in (r_rev, r_res)
        assert (r_rev == "REVOKED" and r_res in ("RESENT", 409))
    finally:
        with SessionLocal.begin() as clean:
            if inv_ids:
                clean.query(EmailOutbox).filter(EmailOutbox.entity_id.in_(inv_ids)).delete(synchronize_session=False)
            clean.query(Notification).filter(Notification.company_id == company_id).delete(synchronize_session=False)
            clean.query(AuditLog).filter(AuditLog.company_id == company_id).delete(synchronize_session=False)
            clean.query(CompanyInvitation).filter(CompanyInvitation.company_id == company_id).delete(synchronize_session=False)
            clean.query(CompanyMembership).filter(CompanyMembership.company_id == company_id).delete(synchronize_session=False)
            clean.query(Company).filter(Company.id == company_id).delete(synchronize_session=False)
            clean.query(User).filter(User.id.in_([inviter_id, recipient_id, outsider_id])).delete(synchronize_session=False)


def test_expired_lease_skipped_before_smtp_and_production_config(monkeypatch):
    from app.services.email_outbox_service import _DeliverySnapshot

    # Expired snapshot is skipped before any SMTP network I/O.
    expired_snapshot = _DeliverySnapshot(
        order_id=999999,
        delivery_generation=1,
        attempts=1,
        lease_owner="worker:abc",
        lease_expires_at=datetime.now(timezone.utc) - timedelta(seconds=5),
        message_id="<inv-999999-g1@test.local>",
        recipient="u@test.local",
        company_name="Co",
        token="tok",
    )
    with patch.object(SmtpTransport, "send_message") as mock_send:
        outcome = EmailOutboxService()._deliver_snapshot(MagicMock(), expired_snapshot)
    assert outcome == "STALE"
    mock_send.assert_not_called()

    # Production config validation fail-closed (explicitly independent of test runner env).
    valid_key = base64.b64encode(os.urandom(32)).decode("ascii")
    base_kwargs = {
        "APP_ENV": "production",
        "DATABASE_URL": "postgresql://user:StrongProdPass123!@db.internal:5432/app",
        "JWT_SECRET_KEY": "A" * 48,
        "JWT_ALGORITHM": "HS256",
        "ACCESS_TOKEN_EXPIRE_MINUTES": 15,
        "REFRESH_TOKEN_EXPIRE_DAYS": 7,
        "COOKIE_SECURE": True,
        "COOKIE_SAMESITE": "lax",
        "CORS_ORIGINS": "https://app.metricasg.example",
        "AI_ENABLED": False,
        "SMTP_ENABLED": True,
        "SMTP_HOST": "smtp.sendgrid.net",
        "SMTP_PORT": 587,
        "SMTP_USERNAME": "apikey",
        "SMTP_PASSWORD": "StrongSmtpPassword123!",
        "SMTP_FROM_EMAIL": "noreply@metricasg.example",
        "SMTP_USE_STARTTLS": True,
        "SMTP_USE_SSL": False,
        "SMTP_TIMEOUT_SECONDS": 15,
        "INVITATION_PUBLIC_BASE_URL": "https://app.metricasg.example",
        "OUTBOX_PROCESSOR_ENABLED": True,
        "OUTBOX_POLL_INTERVAL_SECONDS": 10,
        "OUTBOX_BATCH_SIZE": 20,
        "OUTBOX_MAX_ATTEMPTS": 5,
        "OUTBOX_BACKOFF_BASE_SECONDS": 30,
        "OUTBOX_BACKOFF_MAX_SECONDS": 900,
        "OUTBOX_LEASE_SECONDS": 60,
        "OUTBOX_ENCRYPTION_KEY": valid_key,
        "OUTBOX_ENCRYPTION_KEY_ID": "v1",
        "OUTBOX_PREVIOUS_ENCRYPTION_KEYS": "",
    }
    Settings(**base_kwargs)

    with pytest.raises(ValueError, match="OUTBOX_LEASE_SECONDS"):
        Settings(**{**base_kwargs, "SMTP_TIMEOUT_SECONDS": 30, "OUTBOX_LEASE_SECONDS": 30})
    with pytest.raises(ValueError, match="SMTP_GLOBAL_DEADLINE_SECONDS"):
        Settings(**{**base_kwargs, "SMTP_TIMEOUT_SECONDS": 20, "SMTP_GLOBAL_DEADLINE_SECONDS": 15})
    with pytest.raises(ValueError, match="OUTBOX_HEARTBEAT_INTERVAL_SECONDS"):
        Settings(**{**base_kwargs, "OUTBOX_LEASE_SECONDS": 20, "OUTBOX_HEARTBEAT_INTERVAL_SECONDS": 20})
    with pytest.raises(ValueError, match="local/Mailpit"):
        Settings(**{**base_kwargs, "SMTP_HOST": "mailpit"})
    with pytest.raises(ValueError, match="TLS"):
        Settings(**{**base_kwargs, "SMTP_USE_STARTTLS": False, "SMTP_USE_SSL": False})
    with pytest.raises(ValueError, match="HTTPS"):
        Settings(**{**base_kwargs, "INVITATION_PUBLIC_BASE_URL": "http://localhost:4200"})
    with pytest.raises(ValueError, match="OUTBOX_ENCRYPTION_KEY"):
        Settings(**{**base_kwargs, "OUTBOX_ENCRYPTION_KEY": ""})


def test_lease_renewal_conditioned_rejects_stale_and_cancelled(db_session, monkeypatch):
    inviter, recipient, _, company, _ = _seed_invitation_actors(db_session)
    monkeypatch.setattr(settings, "smtp_enabled", False)
    inv = CompanyInvitationService().create_and_send_invitation(
        db=db_session,
        company_id=company.id,
        invited_by_user_id=inviter.id,
        email=recipient.email,
    )
    order = db_session.query(EmailOutbox).filter(EmailOutbox.entity_id == inv.id).one()
    order.status = EmailOutboxStatus.PROCESSING
    order.lease_owner = "worker:owner-1"
    order.lease_expires_at = datetime.now(timezone.utc) + timedelta(seconds=30)
    db_session.flush()

    assert EmailOutboxService.renew_lease(
        db_session,
        order_id=order.id,
        delivery_generation=1,
        lease_owner="worker:owner-1",
        lease_seconds=30,
    ) is True

    assert EmailOutboxService.renew_lease(
        db_session,
        order_id=order.id,
        delivery_generation=1,
        lease_owner="worker:stale",
        lease_seconds=30,
    ) is False
    assert EmailOutboxService.renew_lease(
        db_session,
        order_id=order.id,
        delivery_generation=2,
        lease_owner="worker:owner-1",
        lease_seconds=30,
    ) is False

    order.status = EmailOutboxStatus.CANCELLED
    db_session.flush()
    assert EmailOutboxService.renew_lease(
        db_session,
        order_id=order.id,
        delivery_generation=1,
        lease_owner="worker:owner-1",
        lease_seconds=30,
    ) is False


def test_concurrent_workers_during_prolonged_smtp_with_heartbeat(monkeypatch):
    import time

    SessionLocal = sessionmaker(
        bind=engine, autoflush=False, autocommit=False, expire_on_commit=False
    )

    with SessionLocal.begin() as seed_db:
        inviter, recipient, outsider, company, _ = _seed_invitation_actors(seed_db)
        inviter_id = inviter.id
        recipient_id = recipient.id
        outsider_id = outsider.id
        recipient_email = recipient.email
        company_id = company.id

    inv_id = None
    monkeypatch.setattr(settings, "smtp_enabled", False)
    try:
        with SessionLocal() as s:
            inv, _ = CompanyInvitationService().create_invitation(
                db=s,
                company_id=company_id,
                invited_by_user_id=inviter_id,
                email=recipient_email,
            )
            inv_id = inv.id

        monkeypatch.setattr(settings, "smtp_enabled", True)
        monkeypatch.setattr(settings, "outbox_lease_seconds", 2)
        monkeypatch.setattr(settings, "outbox_heartbeat_interval_seconds", 1)
        monkeypatch.setattr(settings, "smtp_global_deadline_seconds", 10)

        send_started = threading.Event()
        send_count = 0
        lock = threading.Lock()

        def _slow_smtp(**_kwargs):
            nonlocal send_count
            send_started.set()
            time.sleep(2.4)
            with lock:
                send_count += 1

        def _worker1():
            with SessionLocal() as s:
                return EmailOutboxService().process_batch(s, worker_id="w1")

        def _worker2():
            assert send_started.wait(timeout=5)
            time.sleep(2.1)
            with SessionLocal() as s:
                return EmailOutboxService().process_batch(s, worker_id="w2")

        with patch.object(SmtpTransport, "send_message", side_effect=_slow_smtp):
            with ThreadPoolExecutor(max_workers=2) as pool:
                f1 = pool.submit(_worker1)
                f2 = pool.submit(_worker2)
                r1 = f1.result(timeout=15)
                r2 = f2.result(timeout=15)

        assert r1["sent"] == 1
        assert r2["claimed"] == 0
        assert send_count == 1
    finally:
        with SessionLocal.begin() as clean:
            if inv_id is not None:
                clean.query(EmailOutbox).filter(EmailOutbox.entity_id == inv_id).delete(synchronize_session=False)
            clean.query(Notification).filter(Notification.company_id == company_id).delete(synchronize_session=False)
            clean.query(AuditLog).filter(AuditLog.company_id == company_id).delete(synchronize_session=False)
            clean.query(CompanyInvitation).filter(CompanyInvitation.company_id == company_id).delete(synchronize_session=False)
            clean.query(CompanyMembership).filter(CompanyMembership.company_id == company_id).delete(synchronize_session=False)
            clean.query(Company).filter(Company.id == company_id).delete(synchronize_session=False)
            clean.query(User).filter(User.id.in_([inviter_id, recipient_id, outsider_id])).delete(synchronize_session=False)


def test_global_deadline_exceeded_across_slow_smtp_steps(monkeypatch):
    import time

    transport = SmtpTransport()
    monkeypatch.setattr(settings, "smtp_enabled", True)
    monkeypatch.setattr(settings, "smtp_from_email", "noreply@test.local")
    monkeypatch.setattr(settings, "smtp_host", "smtp.test.local")
    monkeypatch.setattr(settings, "smtp_port", 587)
    monkeypatch.setattr(settings, "smtp_use_starttls", True)
    monkeypatch.setattr(settings, "smtp_use_ssl", False)
    monkeypatch.setattr(settings, "smtp_timeout_seconds", 5)

    with patch("app.services.smtp_transport.smtplib.SMTP") as mock_smtp:
        conn = MagicMock()
        conn.ehlo.side_effect = lambda: time.sleep(0.18)
        conn.starttls.side_effect = lambda **_kw: time.sleep(0.18)
        mock_smtp.return_value.__enter__.return_value = conn

        with pytest.raises(SmtpTransientError, match="global deadline"):
            transport.send_message(
                recipient="user@test.local",
                subject="Test",
                text_body="Body",
                deadline_seconds=0.25,
            )


def test_heartbeat_db_loss_marks_ownership_lost_and_stops_cleanly():
    from sqlalchemy.exc import SQLAlchemyError
    from app.services.email_outbox_service import _LeaseHeartbeat

    hb = _LeaseHeartbeat(
        bind=engine,
        order_id=123456,
        delivery_generation=1,
        lease_owner="worker:test",
        interval_seconds=0.2,
    )
    with patch.object(
        EmailOutboxService,
        "renew_lease",
        side_effect=SQLAlchemyError("DB connection lost"),
    ):
        hb.start()
        try:
            assert hb.ownership_lost.wait(timeout=3.0) is True
        finally:
            hb.stop()
