from typing import Optional

from pydantic import BaseModel, ConfigDict, StrictStr, conint


PositiveId = conint(
    strict=True,
    ge=1,
    le=2147483647,
)

DisplayOrder = conint(
    strict=True,
    ge=0,
    le=2147483647,
)


class CatalogWriteSchema(BaseModel):
    model_config = ConfigDict(extra="forbid")


class AmbitComponentCreate(CatalogWriteSchema):
    ambit_id: PositiveId
    name: StrictStr
    description: Optional[StrictStr] = None
    display_order: DisplayOrder = 0


class AmbitComponentUpdate(CatalogWriteSchema):
    ambit_id: Optional[PositiveId] = None
    name: Optional[StrictStr] = None
    description: Optional[StrictStr] = None
    display_order: Optional[DisplayOrder] = None


class IndicatorCreate(CatalogWriteSchema):
    ambit_id: PositiveId
    question: Optional[StrictStr] = None
    title: Optional[StrictStr] = None
    component_id: Optional[PositiveId] = None


class IndicatorUpdate(CatalogWriteSchema):
    ambit_id: Optional[PositiveId] = None
    question: Optional[StrictStr] = None
    title: Optional[StrictStr] = None
    component_id: Optional[PositiveId] = None
