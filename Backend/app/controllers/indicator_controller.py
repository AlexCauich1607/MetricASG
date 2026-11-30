from app.controllers.base_controller import BaseController
from app.models.indicator_model import Indicator
from app.methodology_component_schemas import (
    IndicatorCreate,
    IndicatorUpdate,
)
from app.services.methodology_catalog_service import MethodologyCatalogService

class IndicatorsController(BaseController):
    model = Indicator
    prefix = "indicators"
    create_only_admin = True
    update_only_admin = True
    delete_only_admin = True
    service_class = MethodologyCatalogService
    create_schema = IndicatorCreate
    update_schema = IndicatorUpdate