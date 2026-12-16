from app.models.reevaluation_reminder_model import ReminderType
from app.services.smtp_transport import SmtpTransport


class ReevaluationEmailService:
    SUBJECTS = {
        ReminderType.FIRST: "Tu próxima evaluación ASG se acerca",
        ReminderType.SECOND: "Recordatorio de evaluación ASG",
        ReminderType.DUE: "Hoy corresponde realizar tu evaluación ASG",
    }

    def __init__(self, transport: SmtpTransport | None = None) -> None:
        self.transport = transport or SmtpTransport()

    def send(self, recipient: str, reminder) -> None:
        self.transport.send_message(
            recipient=recipient,
            subject=self.SUBJECTS[reminder.reminder_type],
            text_body=self._build_message(reminder),
        )

    def _build_message(self, reminder) -> str:
        target_date = reminder.target_date.strftime("%d/%m/%Y")

        if reminder.reminder_type == ReminderType.FIRST:
            introduction = (
                "Tu próxima evaluación ASG está programada "
                "dentro de 30 días."
            )
        elif reminder.reminder_type == ReminderType.SECOND:
            introduction = (
                "Faltan 7 días para tu próxima evaluación ASG."
            )
        else:
            introduction = (
                "Hoy es la fecha programada para tu "
                "próxima evaluación ASG."
            )

        return (
            "Hola,\n\n"
            f"{introduction}\n\n"
            f"Fecha de evaluación: {target_date}\n\n"
            "Ingresa a MetricASG para consultar tu información "
            "y realizar tu próxima evaluación cuando esté habilitada.\n\n"
            "Saludos,\n"
            "Equipo MetricASG"
        )
