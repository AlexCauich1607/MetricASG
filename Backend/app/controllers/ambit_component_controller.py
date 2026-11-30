from app.controllers.base_controller import BaseController
from app.models.ambit_component_model import AmbitComponent
from app.methodology_component_schemas import (
    AmbitComponentCreate,
    AmbitComponentUpdate,
)
from app.services.methodology_catalog_service import MethodologyCatalogService


class AmbitComponentsController(BaseController):
    model = AmbitComponent
    prefix = "ambit-components"
    create_only_admin = True
    update_only_admin = True
    delete_only_admin = True
    service_class = MethodologyCatalogService
    create_schema = AmbitComponentCreate
    update_schema = AmbitComponentUpdate
