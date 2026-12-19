from dataclasses import dataclass
from datetime import datetime, timedelta, timezone
import logging
import socket
import threading
import time
import uuid

from sqlalchemy import and_, func, or_
from sqlalchemy.engine import Connection, Engine
from sqlalchemy.exc import SQLAlchemyError
from sqlalchemy.orm import Session, sessionmaker

from app.core.config import settings
from app.core.outbox_crypto import (
    OutboxKeyUnavailableError,
    OutboxPayloadCorruptError,
    decrypt_outbox_payload,
    encrypt_outbox_payload,
)
from app.core.roles import CompanyRole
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
from app.models.user_model import User
from app.services.company_invitation_email_service import (
    CompanyInvitationEmailService,
)
from app.services.smtp_transport import (
    SmtpAmbiguousError,
    SmtpDisabledError,
    SmtpPermanentError,
    SmtpTransientError,
    SmtpTransport,
)

logger = logging.getLogger(__name__)


class SmtpRateLimiter:
    """Thread-safe in-process pacer for SMTP delivery attempts.

    Preserves spacing across consecutive batches and concurrent threads in the
    same process. When multiple OS processes/containers emit SMTP, configure
    OUTBOX_INLINE_DELIVERY_ENABLED=false so reminder_scheduler is the sole emitter.
    """

    def __init__(self, *, clock=None, sleeper=None) -> None:
        self._clock = clock or time.monotonic
        self._sleeper = sleeper or time.sleep
        self._lock = threading.Lock()
        self._next_allowed_at: float | None = None

    def reset(self) -> None:
        with self._lock:
            self._next_allowed_at = None

    def acquire(self, min_interval_seconds: float) -> float:
        interval = float(min_interval_seconds or 0.0)
        if interval <= 0.0:
            return 0.0

        with self._lock:
            now = float(self._clock())
            if self._next_allowed_at is None or now >= self._next_allowed_at:
                scheduled_at = now
                wait_seconds = 0.0
            else:
                scheduled_at = self._next_allowed_at
                wait_seconds = scheduled_at - now
            self._next_allowed_at = scheduled_at + interval

        if wait_seconds > 0.0:
            self._sleeper(wait_seconds)
        return wait_seconds


_DEFAULT_SMTP_RATE_LIMITER = SmtpRateLimiter()


@dataclass(frozen=True)
class _DeliverySnapshot:
    order_id: int
    delivery_generation: int
    attempts: int
    lease_owner: str
    lease_expires_at: datetime
    message_id: str | None
    recipient: str
    company_name: str
    token: str


class _LeaseHeartbeat:
    """Periodically renews an active Outbox lease using an independent DB session."""

    def __init__(
        self,
        *,
        bind: Engine | Connection,
        order_id: int,
        delivery_generation: int,
        lease_owner: str,
        interval_seconds: float,
    ) -> None:
        self._session_factory = sessionmaker(
            bind=bind,
            autoflush=False,
            autocommit=False,
            expire_on_commit=False,
        )
        self._order_id = order_id
        self._delivery_generation = delivery_generation
        self._lease_owner = lease_owner
        self._interval_seconds = max(0.2, interval_seconds)
        self._stop_event = threading.Event()
        self.ownership_lost = threading.Event()
        self._sock_lock = threading.Lock()
        self._active_socket: socket.socket | None = None
        self._thread: threading.Thread | None = None
        self.renewal_count = 0

    def set_socket(self, sock: socket.socket | None) -> None:
        with self._sock_lock:
            self._active_socket = sock

    def _abort_socket(self) -> None:
        with self._sock_lock:
            sock = self._active_socket
            self._active_socket = None
        if sock is not None:
            try:
                sock.shutdown(socket.SHUT_RDWR)
            except OSError:
                pass
            try:
                sock.close()
            except OSError:
                pass

    def start(self) -> None:
        self._thread = threading.Thread(
            target=self._run,
            name=f"outbox-hb-{self._order_id}-g{self._delivery_generation}",
            daemon=True,
        )
        self._thread.start()

    def stop(self) -> None:
        self._stop_event.set()
        self.set_socket(None)
        if self._thread is not None:
            self._thread.join(timeout=5.0)
            self._thread = None

    def _run(self) -> None:
        while not self._stop_event.wait(self._interval_seconds):
            try:
                with self._session_factory() as hb_db:
                    renewed = EmailOutboxService.renew_lease(
                        hb_db,
                        order_id=self._order_id,
                        delivery_generation=self._delivery_generation,
                        lease_owner=self._lease_owner,
                    )
                if not renewed:
                    logger.warning(
                        "Outbox lease renewal rejected (order_id=%s, gen=%s)",
                        self._order_id,
                        self._delivery_generation,
                    )
                    self.ownership_lost.set()
                    self._abort_socket()
                    return
                self.renewal_count += 1
            except SQLAlchemyError:
                logger.warning(
                    "Outbox lease heartbeat lost DB connectivity (order_id=%s, gen=%s)",
                    self._order_id,
                    self._delivery_generation,
                )
                self.ownership_lost.set()
                self._abort_socket()
                return


class EmailOutboxService:
    ENTITY_COMPANY_INVITATION = "company_invitation"

    def __init__(self, transport: SmtpTransport | None = None) -> None:
        self.transport = transport or SmtpTransport()

    @staticmethod
    def _utc_now() -> datetime:
        return datetime.now(timezone.utc)

    @staticmethod
    def _build_message_id(entity_id: int, generation: int) -> str:
        from_email = settings.smtp_from_email.strip()
        domain = (
            from_email.split("@", 1)[1]
            if "@" in from_email and from_email.split("@", 1)[1]
            else "metricasg.local"
        )
        return f"<inv-{entity_id}-g{generation}@{domain}>"

    @staticmethod
    def _compute_next_attempt(now: datetime, attempts: int) -> datetime:
        exponent = max(0, attempts - 1)
        delay = min(
            settings.outbox_backoff_base_seconds * (2 ** exponent),
            settings.outbox_backoff_max_seconds,
        )
        return now + timedelta(seconds=delay)

    @staticmethod
    def renew_lease(
        db: Session,
        *,
        order_id: int,
        delivery_generation: int,
        lease_owner: str,
        lease_seconds: int | None = None,
    ) -> bool:
        """Conditioned lease renewal using DB server clock (func.now())."""
        duration = int(lease_seconds or settings.outbox_lease_seconds)
        updated = (
            db.query(EmailOutbox)
            .filter(
                EmailOutbox.id == order_id,
                EmailOutbox.delivery_generation == delivery_generation,
                EmailOutbox.status == EmailOutboxStatus.PROCESSING,
                EmailOutbox.lease_owner == lease_owner,
                EmailOutbox.lease_expires_at.isnot(None),
                EmailOutbox.lease_expires_at > func.now(),
            )
            .update(
                {
                    EmailOutbox.lease_expires_at: (
                        func.now() + timedelta(seconds=duration)
                    ),
                },
                synchronize_session=False,
            )
        )
        db.commit()
        return updated == 1

    def enqueue_company_invitation_email(
        self,
        db: Session,
        *,
        invitation: CompanyInvitation,
        company_name: str,
        token: str,
        event_type: str,
    ) -> EmailOutbox:
        """Create an encrypted outbox order in the same DB transaction as the invitation."""
        now = self._utc_now()

        (
            db.query(EmailOutbox)
            .filter(
                EmailOutbox.entity_type == self.ENTITY_COMPANY_INVITATION,
                EmailOutbox.entity_id == invitation.id,
                EmailOutbox.status.in_(
                    [
                        EmailOutboxStatus.PENDING,
                        EmailOutboxStatus.RETRY_PENDING,
                        EmailOutboxStatus.PROCESSING,
                    ]
                ),
            )
            .update(
                {
                    EmailOutbox.status: EmailOutboxStatus.CANCELLED,
                    EmailOutbox.cancelled_at: now,
                    EmailOutbox.encrypted_payload: None,
                    EmailOutbox.lease_owner: None,
                    EmailOutbox.lease_expires_at: None,
                    EmailOutbox.last_result: "Superseded by newer delivery generation",
                },
                synchronize_session=False,
            )
        )

        max_gen = (
            db.query(func.max(EmailOutbox.delivery_generation))
            .filter(
                EmailOutbox.entity_type == self.ENTITY_COMPANY_INVITATION,
                EmailOutbox.entity_id == invitation.id,
            )
            .scalar()
        )
        generation = int(max_gen or 0) + 1

        key_id, encrypted_blob = encrypt_outbox_payload(
            {
                "recipient": invitation.email,
                "company_name": company_name,
                "token": token,
            },
            entity_type=self.ENTITY_COMPANY_INVITATION,
            entity_id=invitation.id,
            delivery_generation=generation,
            event_type=event_type,
        )

        order = EmailOutbox(
            event_type=event_type,
            entity_type=self.ENTITY_COMPANY_INVITATION,
            entity_id=invitation.id,
            delivery_generation=generation,
            deduplication_key=f"{self.ENTITY_COMPANY_INVITATION}:{invitation.id}:g{generation}",
            status=EmailOutboxStatus.PENDING,
            attempts=0,
            next_attempt_at=now,
            encrypted_payload=encrypted_blob,
            encryption_key_id=key_id,
            message_id=self._build_message_id(invitation.id, generation),
        )
        db.add(order)
        db.flush()
        return order

    def cancel_pending_for_entity(
        self,
        db: Session,
        *,
        entity_type: str,
        entity_id: int,
        reason: str,
    ) -> int:
        now = self._utc_now()
        return (
            db.query(EmailOutbox)
            .filter(
                EmailOutbox.entity_type == entity_type,
                EmailOutbox.entity_id == entity_id,
                EmailOutbox.status.in_(
                    [
                        EmailOutboxStatus.PENDING,
                        EmailOutboxStatus.RETRY_PENDING,
                        EmailOutboxStatus.PROCESSING,
                    ]
                ),
            )
            .update(
                {
                    EmailOutbox.status: EmailOutboxStatus.CANCELLED,
                    EmailOutbox.cancelled_at: now,
                    EmailOutbox.encrypted_payload: None,
                    EmailOutbox.lease_owner: None,
                    EmailOutbox.lease_expires_at: None,
                    EmailOutbox.last_error_category: "DOMAIN_INVALID",
                    EmailOutbox.last_result: reason[:255],
                },
                synchronize_session=False,
            )
        )

    def _validate_invitation_domain(
        self,
        db: Session,
        invitation_id: int,
    ) -> str | None:
        now = self._utc_now()
        invitation = db.get(CompanyInvitation, invitation_id)
        if invitation is None:
            return "Invitation not found"
        if invitation.status != CompanyInvitationStatus.PENDING:
            return f"Invitation status is {invitation.status.value}"
        if invitation.expires_at <= now:
            invitation.status = CompanyInvitationStatus.EXPIRED
            return "Invitation expired"

        company = db.get(Company, invitation.company_id)
        if company is None or not company.active:
            return "Company inactive or missing"

        inviter = db.get(User, invitation.invited_by_user_id)
        if inviter is None or not inviter.active:
            return "Inviting user inactive"

        membership = (
            db.query(CompanyMembership.id)
            .filter(
                CompanyMembership.user_id == inviter.id,
                CompanyMembership.company_id == invitation.company_id,
                CompanyMembership.status == CompanyMembershipStatus.ACTIVE,
                CompanyMembership.role == CompanyRole.COMPANY_ADMIN,
            )
            .first()
        )
        if membership is None:
            return "Inviting user no longer COMPANY_ADMIN"

        return None

    def _confirm_order_outcome(
        self,
        db: Session,
        *,
        order_id: int,
        delivery_generation: int,
        lease_owner: str,
        values: dict,
    ) -> bool:
        updated = (
            db.query(EmailOutbox)
            .filter(
                EmailOutbox.id == order_id,
                EmailOutbox.delivery_generation == delivery_generation,
                EmailOutbox.status == EmailOutboxStatus.PROCESSING,
                EmailOutbox.lease_owner == lease_owner,
            )
            .update(values, synchronize_session=False)
        )
        return updated == 1

    def _claim_single_eligible_order(
        self,
        db: Session,
        *,
        worker_prefix: str,
        specific_order_id: int | None = None,
    ) -> tuple[_DeliverySnapshot | None, str | None]:
        """Claim at most one eligible order, validate domain & decrypt, then commit before SMTP."""
        now = self._utc_now()
        query = db.query(EmailOutbox)

        if specific_order_id is not None:
            query = query.filter(
                EmailOutbox.id == specific_order_id,
                EmailOutbox.status == EmailOutboxStatus.PENDING,
            )
        else:
            query = query.filter(
                or_(
                    and_(
                        EmailOutbox.status.in_(
                            [EmailOutboxStatus.PENDING, EmailOutboxStatus.RETRY_PENDING]
                        ),
                        EmailOutbox.next_attempt_at <= now,
                    ),
                    and_(
                        EmailOutbox.status == EmailOutboxStatus.PROCESSING,
                        EmailOutbox.lease_expires_at.isnot(None),
                        EmailOutbox.lease_expires_at <= func.now(),
                    ),
                )
            ).order_by(EmailOutbox.next_attempt_at.asc(), EmailOutbox.id.asc())

        order = query.with_for_update(skip_locked=True).first()
        if order is None:
            return None, None

        if order.attempts >= settings.outbox_max_attempts:
            order.status = EmailOutboxStatus.FAILED_PERMANENT
            order.encrypted_payload = None
            order.lease_owner = None
            order.lease_expires_at = None
            order.last_error_category = "AMBIGUOUS"
            order.last_result = "Max delivery attempts exhausted (expired lease)"
            db.commit()
            return None, "FAILED_PERMANENT"

        invalid_reason = self._validate_invitation_domain(db, order.entity_id)
        if invalid_reason is not None:
            order.status = EmailOutboxStatus.CANCELLED
            order.cancelled_at = now
            order.encrypted_payload = None
            order.lease_owner = None
            order.lease_expires_at = None
            order.last_error_category = "DOMAIN_INVALID"
            order.last_result = invalid_reason[:255]
            db.commit()
            return None, "CANCELLED"

        try:
            payload = decrypt_outbox_payload(
                order.encrypted_payload or "",
                key_id=order.encryption_key_id,
                entity_type=order.entity_type,
                entity_id=order.entity_id,
                delivery_generation=order.delivery_generation,
                event_type=order.event_type,
            )
        except OutboxKeyUnavailableError as exc:
            order.status = EmailOutboxStatus.RETRY_PENDING
            order.next_attempt_at = self._compute_next_attempt(now, max(1, order.attempts))
            order.lease_owner = None
            order.lease_expires_at = None
            order.last_error_category = "KEY_UNAVAILABLE"
            order.last_result = str(exc)[:255]
            db.commit()
            return None, "RETRY_PENDING"
        except OutboxPayloadCorruptError:
            order.status = EmailOutboxStatus.FAILED_PERMANENT
            order.encrypted_payload = None
            order.lease_owner = None
            order.lease_expires_at = None
            order.last_error_category = "CRYPTO_CORRUPT"
            order.last_result = "Outbox payload corrupt or failed authentication"
            db.commit()
            return None, "FAILED_PERMANENT"

        acquisition_id = f"{worker_prefix}:{uuid.uuid4().hex}"
        lease_seconds = int(settings.outbox_lease_seconds)
        lease_until = now + timedelta(seconds=lease_seconds)

        order.status = EmailOutboxStatus.PROCESSING
        order.lease_owner = acquisition_id
        order.lease_expires_at = func.now() + timedelta(seconds=lease_seconds)
        order.attempts += 1

        snapshot = _DeliverySnapshot(
            order_id=order.id,
            delivery_generation=order.delivery_generation,
            attempts=order.attempts,
            lease_owner=acquisition_id,
            lease_expires_at=lease_until,
            message_id=order.message_id,
            recipient=payload["recipient"],
            company_name=payload["company_name"],
            token=payload["token"],
        )
        db.commit()
        return snapshot, None

    def _deliver_snapshot(
        self,
        db: Session,
        snapshot: _DeliverySnapshot,
    ) -> str:
        if self._utc_now() >= snapshot.lease_expires_at:
            return "STALE"

        bind = db.get_bind() if hasattr(db, "get_bind") else None
        heartbeat: _LeaseHeartbeat | None = None
        if isinstance(bind, (Engine, Connection)):
            heartbeat = _LeaseHeartbeat(
                bind=bind,
                order_id=snapshot.order_id,
                delivery_generation=snapshot.delivery_generation,
                lease_owner=snapshot.lease_owner,
                interval_seconds=float(settings.effective_outbox_heartbeat_seconds),
            )
            heartbeat.start()

        email_service = CompanyInvitationEmailService(transport=self.transport)
        try:
            email_service.send(
                recipient=snapshot.recipient,
                company_name=snapshot.company_name,
                token=snapshot.token,
                message_id=snapshot.message_id,
                deadline_seconds=float(settings.smtp_global_deadline_seconds),
                should_abort=heartbeat.ownership_lost.is_set if heartbeat else None,
                on_socket_open=heartbeat.set_socket if heartbeat else None,
            )
            if heartbeat is not None:
                heartbeat.stop()

            now = self._utc_now()
            confirmed = self._confirm_order_outcome(
                db,
                order_id=snapshot.order_id,
                delivery_generation=snapshot.delivery_generation,
                lease_owner=snapshot.lease_owner,
                values={
                    EmailOutbox.status: EmailOutboxStatus.SENT,
                    EmailOutbox.sent_at: now,
                    EmailOutbox.encrypted_payload: None,
                    EmailOutbox.lease_owner: None,
                    EmailOutbox.lease_expires_at: None,
                    EmailOutbox.last_error_category: None,
                    EmailOutbox.last_result: "Accepted by SMTP",
                },
            )
            db.commit()
            return "SENT" if confirmed else "STALE"
        except SmtpPermanentError as exc:
            if heartbeat is not None:
                heartbeat.stop()
            confirmed = self._confirm_order_outcome(
                db,
                order_id=snapshot.order_id,
                delivery_generation=snapshot.delivery_generation,
                lease_owner=snapshot.lease_owner,
                values={
                    EmailOutbox.status: EmailOutboxStatus.FAILED_PERMANENT,
                    EmailOutbox.encrypted_payload: None,
                    EmailOutbox.lease_owner: None,
                    EmailOutbox.lease_expires_at: None,
                    EmailOutbox.last_error_category: exc.category,
                    EmailOutbox.last_result: exc.message[:255],
                },
            )
            db.commit()
            return "FAILED_PERMANENT" if confirmed else "STALE"
        except (SmtpTransientError, SmtpAmbiguousError, SmtpDisabledError) as exc:
            if heartbeat is not None:
                heartbeat.stop()
            now = self._utc_now()
            exhausted = snapshot.attempts >= settings.outbox_max_attempts
            values = (
                {
                    EmailOutbox.status: EmailOutboxStatus.FAILED_PERMANENT,
                    EmailOutbox.encrypted_payload: None,
                    EmailOutbox.lease_owner: None,
                    EmailOutbox.lease_expires_at: None,
                    EmailOutbox.last_error_category: exc.category,
                    EmailOutbox.last_result: exc.message[:255],
                }
                if exhausted
                else {
                    EmailOutbox.status: EmailOutboxStatus.RETRY_PENDING,
                    EmailOutbox.next_attempt_at: self._compute_next_attempt(
                        now, snapshot.attempts
                    ),
                    EmailOutbox.lease_owner: None,
                    EmailOutbox.lease_expires_at: None,
                    EmailOutbox.last_error_category: exc.category,
                    EmailOutbox.last_result: exc.message[:255],
                }
            )
            try:
                confirmed = self._confirm_order_outcome(
                    db,
                    order_id=snapshot.order_id,
                    delivery_generation=snapshot.delivery_generation,
                    lease_owner=snapshot.lease_owner,
                    values=values,
                )
                db.commit()
            except SQLAlchemyError:
                db.rollback()
                return "STALE"
            if not confirmed:
                return "STALE"
            return "FAILED_PERMANENT" if exhausted else "RETRY_PENDING"
        finally:
            if heartbeat is not None:
                heartbeat.stop()

    def deliver_single_order(
        self,
        db: Session,
        *,
        order_id: int,
        worker_id: str | None = None,
        rate_limiter: SmtpRateLimiter | None = None,
    ) -> str:
        """Attempt immediate delivery when SMTP and inline delivery are enabled; otherwise leave PENDING."""
        if not settings.smtp_enabled or not getattr(settings, "outbox_inline_delivery_enabled", True):
            return "PENDING"

        limiter = rate_limiter or _DEFAULT_SMTP_RATE_LIMITER
        min_interval = float(getattr(settings, "smtp_min_interval_seconds", 0.0) or 0.0)
        limiter.acquire(min_interval)

        snapshot, terminal_outcome = self._claim_single_eligible_order(
            db,
            worker_prefix=worker_id or "inline",
            specific_order_id=order_id,
        )
        if snapshot is None:
            return terminal_outcome or "SKIPPED"
        return self._deliver_snapshot(db, snapshot)

    def process_batch(
        self,
        db: Session,
        *,
        worker_id: str | None = None,
        batch_size: int | None = None,
        rate_limiter: SmtpRateLimiter | None = None,
    ) -> dict[str, int]:
        """Claim and deliver eligible orders one-by-one without holding DB locks during SMTP."""
        stats = {
            "claimed": 0,
            "sent": 0,
            "retry_pending": 0,
            "failed_permanent": 0,
            "cancelled": 0,
            "stale": 0,
        }
        if not settings.smtp_enabled:
            return stats

        limit = batch_size or settings.outbox_batch_size
        worker_prefix = worker_id or "worker"
        limiter = rate_limiter or _DEFAULT_SMTP_RATE_LIMITER
        min_interval = float(getattr(settings, "smtp_min_interval_seconds", 0.0) or 0.0)

        for _ in range(limit):
            limiter.acquire(min_interval)
            snapshot, terminal_outcome = self._claim_single_eligible_order(
                db,
                worker_prefix=worker_prefix,
            )
            if snapshot is None:
                if terminal_outcome is None:
                    break
                stats["claimed"] += 1
                key = terminal_outcome.lower()
                if key in stats:
                    stats[key] += 1
                continue

            stats["claimed"] += 1
            outcome = self._deliver_snapshot(db, snapshot)
            key = outcome.lower()
            if key in stats:
                stats[key] += 1

        if stats["claimed"] > 0:
            logger.info("Outbox batch processed: %s", stats)
        return stats
