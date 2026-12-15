from app.controllers.base_controller import AccessPolicy, BaseController
from app.models.indicator_model import Indicator
from app.methodology_component_schemas import (
    IndicatorCreate,
    IndicatorUpdate,
)
from app.services.methodology_catalog_service import MethodologyCatalogService

class IndicatorsController(BaseController):
    model = Indicator
    prefix = "indicators"
    read_policy = AccessPolicy.AUTHENTICATED
    read_all_policy = AccessPolicy.AUTHENTICATED
    create_policy = AccessPolicy.ADMIN
    update_policy = AccessPolicy.ADMIN
    delete_policy = AccessPolicy.ADMIN
    service_class = MethodologyCatalogService
    create_schema = IndicatorCreate
    update_schema = IndicatorUpdate