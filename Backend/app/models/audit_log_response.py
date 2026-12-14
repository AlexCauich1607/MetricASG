from datetime import datetime
from typing import Annotated, Any

from pydantic import BaseModel, ConfigDict, PlainSerializer, WithJsonSchema


IsoDatetime = Annotated[
    datetime,
    PlainSerializer(lambda value: value.isoformat(), when_used="json"),
    WithJsonSchema({"type": "string", "format": "date-time"}),
]


class AuditLogItemResponse(BaseModel):
    model_config = ConfigDict(from_attributes=True)

    id: int
    actor_id: int | None
    company_id: int | None
    action: str
    resource_type: str
    resource_id: int | None
    context: Any
    created_at: IsoDatetime


class AuditLogsResponse(BaseModel):
    total: int
    limit: int
    offset: int
    items: list[AuditLogItemResponse]
