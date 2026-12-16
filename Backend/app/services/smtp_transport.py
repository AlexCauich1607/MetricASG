from collections.abc import Callable
from email.message import EmailMessage
import logging
import smtplib
import socket
import ssl
import time

from app.core.config import settings

logger = logging.getLogger(__name__)


class SmtpTransportError(Exception):
    def __init__(self, message: str, category: str) -> None:
        super().__init__(message)
        self.category = category
        self.message = message


class SmtpDisabledError(SmtpTransportError, RuntimeError):
    def __init__(self) -> None:
        super().__init__("SMTP is disabled", category="DISABLED")


class SmtpTransientError(SmtpTransportError):
    def __init__(self, message: str) -> None:
        super().__init__(message, category="TRANSIENT")


class SmtpPermanentError(SmtpTransportError):
    def __init__(self, message: str) -> None:
        super().__init__(message, category="PERMANENT")


class SmtpAmbiguousError(SmtpTransportError):
    def __init__(self, message: str) -> None:
        super().__init__(message, category="AMBIGUOUS")


def _sanitize_header(value: str, field_name: str) -> str:
    if not value or not isinstance(value, str):
        raise SmtpPermanentError(f"Missing required header: {field_name}")
    if "\r" in value or "\n" in value:
        raise SmtpPermanentError(f"Invalid CRLF sequence in header: {field_name}")
    return value.strip()


def _build_ssl_context() -> ssl.SSLContext:
    ctx = ssl.create_default_context()
    ctx.check_hostname = True
    ctx.verify_mode = ssl.CERT_REQUIRED
    return ctx


def _classify_refused_recipients(refused: dict) -> SmtpTransportError:
    codes = [info[0] for info in refused.values() if isinstance(info, tuple) and info]
    if codes and all(400 <= int(code) < 500 for code in codes):
        return SmtpTransientError(f"SMTP temporary recipient refusal ({codes[0]})")
    code_label = codes[0] if codes else "5xx"
    return SmtpPermanentError(f"SMTP permanent recipient refusal ({code_label})")


class SmtpTransport:
    """Centralized, fail-closed SMTP transport shared by invitations and reminders."""

    @staticmethod
    def ensure_available() -> None:
        if not settings.smtp_enabled:
            raise SmtpDisabledError()

    def build_message(
        self,
        *,
        recipient: str,
        subject: str,
        text_body: str,
        html_body: str | None = None,
        message_id: str | None = None,
    ) -> EmailMessage:
        from_addr = _sanitize_header(settings.smtp_from_email, "From")
        to_addr = _sanitize_header(recipient, "To")
        clean_subject = _sanitize_header(subject, "Subject")

        message = EmailMessage()
        message["From"] = from_addr
        message["To"] = to_addr
        message["Subject"] = clean_subject
        if message_id:
            message["Message-ID"] = _sanitize_header(message_id, "Message-ID")

        message.set_content(text_body, subtype="plain", charset="utf-8")
        if html_body:
            message.add_alternative(html_body, subtype="html", charset="utf-8")
        return message

    def send_message(
        self,
        *,
        recipient: str,
        subject: str,
        text_body: str,
        html_body: str | None = None,
        message_id: str | None = None,
        deadline_seconds: float | None = None,
        should_abort: Callable[[], bool] | None = None,
        on_socket_open: Callable[[socket.socket | None], None] | None = None,
    ) -> None:
        self.ensure_available()
        message = self.build_message(
            recipient=recipient,
            subject=subject,
            text_body=text_body,
            html_body=html_body,
            message_id=message_id,
        )

        socket_timeout = float(settings.smtp_timeout_seconds)
        raw_deadline = (
            deadline_seconds
            if deadline_seconds is not None
            else getattr(settings, "smtp_global_deadline_seconds", 45)
        )
        effective_deadline = float(raw_deadline) if isinstance(raw_deadline, (int, float)) else 45.0
        deadline = time.monotonic() + effective_deadline
        ssl_context = _build_ssl_context()
        send_attempted = False
        send_accepted = False

        def _check_budget() -> float:
            if should_abort is not None and should_abort():
                if send_attempted:
                    raise SmtpAmbiguousError("SMTP aborted after send attempt due to lease loss")
                raise SmtpTransientError("SMTP aborted due to lease ownership loss")
            remaining = deadline - time.monotonic()
            if remaining <= 0:
                if send_attempted:
                    raise SmtpAmbiguousError("SMTP global deadline exceeded after send attempt")
                raise SmtpTransientError("SMTP global deadline exceeded")
            return min(socket_timeout, remaining)

        def _apply_socket_budget(smtp_obj) -> None:
            budget = _check_budget()
            sock = getattr(smtp_obj, "sock", None)
            if isinstance(sock, socket.socket):
                sock.settimeout(budget)
                if on_socket_open is not None:
                    on_socket_open(sock)

        try:
            connect_timeout = _check_budget()
            if settings.smtp_use_ssl:
                client_ctx = smtplib.SMTP_SSL(
                    settings.smtp_host,
                    settings.smtp_port,
                    timeout=connect_timeout,
                    context=ssl_context,
                )
            else:
                client_ctx = smtplib.SMTP(
                    settings.smtp_host,
                    settings.smtp_port,
                    timeout=connect_timeout,
                )

            with client_ctx as smtp:
                _apply_socket_budget(smtp)
                smtp.ehlo()
                if not settings.smtp_use_ssl and settings.smtp_use_starttls:
                    _apply_socket_budget(smtp)
                    smtp.starttls(context=ssl_context)
                    _apply_socket_budget(smtp)
                    smtp.ehlo()

                if settings.smtp_username:
                    _apply_socket_budget(smtp)
                    smtp.login(settings.smtp_username, settings.smtp_password)

                _apply_socket_budget(smtp)
                send_attempted = True
                refused = smtp.send_message(message)
                if refused:
                    raise _classify_refused_recipients(refused)
                send_accepted = True

            logger.info(
                "SMTP delivery accepted (message_id=%s)",
                message_id or "unset",
            )
        except SmtpTransportError:
            raise
        except smtplib.SMTPAuthenticationError as exc:
            if 400 <= getattr(exc, "smtp_code", 535) < 500:
                raise SmtpTransientError(f"SMTP temporary authentication error ({exc.smtp_code})") from exc
            raise SmtpPermanentError("SMTP authentication failed") from exc
        except smtplib.SMTPRecipientsRefused as exc:
            raise _classify_refused_recipients(exc.recipients) from exc
        except smtplib.SMTPNotSupportedError as exc:
            raise SmtpPermanentError("SMTP required capability (e.g. STARTTLS) not supported") from exc
        except smtplib.SMTPResponseException as exc:
            if 400 <= exc.smtp_code < 500:
                raise SmtpTransientError(f"SMTP transient error ({exc.smtp_code})") from exc
            raise SmtpPermanentError(f"SMTP permanent error ({exc.smtp_code})") from exc
        except ssl.SSLCertVerificationError as exc:
            raise SmtpPermanentError("SMTP TLS certificate verification failed") from exc
        except (TimeoutError, socket.timeout) as exc:
            if send_accepted:
                logger.warning("SMTP close/QUIT timed out after accepted delivery (message_id=%s)", message_id or "unset")
                return
            if send_attempted:
                raise SmtpAmbiguousError("SMTP timeout after send attempt") from exc
            raise SmtpTransientError("SMTP connection timeout") from exc
        except (smtplib.SMTPException, ssl.SSLError, OSError) as exc:
            if send_accepted:
                logger.warning("SMTP close/QUIT failed after accepted delivery (message_id=%s)", message_id or "unset")
                return
            if should_abort is not None and should_abort():
                if send_attempted:
                    raise SmtpAmbiguousError("SMTP interrupted after send attempt due to lease loss") from exc
                raise SmtpTransientError("SMTP interrupted due to lease ownership loss") from exc
            if send_attempted:
                raise SmtpAmbiguousError("SMTP connection lost during send") from exc
            raise SmtpTransientError("SMTP transient transport failure") from exc
        finally:
            if on_socket_open is not None:
                on_socket_open(None)
