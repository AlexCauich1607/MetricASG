import html

from app.core.config import settings
from app.services.smtp_transport import SmtpTransport


class CompanyInvitationEmailService:
    def __init__(self, transport: SmtpTransport | None = None) -> None:
        self.transport = transport or SmtpTransport()

    @staticmethod
    def ensure_available() -> None:
        SmtpTransport.ensure_available()

    def send(
        self,
        recipient: str,
        company_name: str,
        token: str,
        message_id: str | None = None,
        deadline_seconds: float | None = None,
        should_abort=None,
        on_socket_open=None,
    ) -> None:
        text_body = self._build_message(company_name=company_name, token=token)
        html_body = self._build_html_message(company_name=company_name, token=token)
        self.transport.send_message(
            recipient=recipient,
            subject="Invitación para unirte a una empresa en MetricASG",
            text_body=text_body,
            html_body=html_body,
            message_id=message_id,
            deadline_seconds=deadline_seconds,
            should_abort=should_abort,
            on_socket_open=on_socket_open,
        )

    def _build_message(self, company_name: str, token: str) -> str:
        base_url = settings.invitation_public_base_url.strip().rstrip("/")
        link_block = (
            f"\nEnlace de acceso: {base_url}/user/home\n"
            if base_url
            else ""
        )
        return (
            "Hola,\n\n"
            f"Has recibido una invitación para unirte a "
            f"{company_name} en MetricASG.\n\n"
            "Para aceptar la invitación, inicia sesión en "
            "MetricASG y utiliza el siguiente código:\n\n"
            f"{token}\n"
            f"{link_block}\n"
            "La invitación es válida durante 7 días.\n"
            "Si no esperabas esta invitación, puedes ignorar "
            "este mensaje.\n\n"
            "Saludos,\n"
            "Equipo MetricASG"
        )

    def _build_html_message(self, company_name: str, token: str) -> str:
        safe_company = html.escape(company_name)
        safe_token = html.escape(token)
        return (
            "<p>Hola,</p>"
            f"<p>Has recibido una invitación para unirte a <strong>{safe_company}</strong> en MetricASG.</p>"
            "<p>Para aceptar la invitación, inicia sesión en MetricASG y utiliza el siguiente código:</p>"
            f"<p><code>{safe_token}</code></p>"
            "<p>La invitación es válida durante 7 días.</p>"
            "<p>Saludos,<br>Equipo MetricASG</p>"
        )
