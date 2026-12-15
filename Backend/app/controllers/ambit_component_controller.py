from app.controllers.base_controller import AccessPolicy, BaseController
from app.models.ambit_component_model import AmbitComponent
from app.methodology_component_schemas import (
    AmbitComponentCreate,
    AmbitComponentUpdate,
)
from app.services.methodology_catalog_service import MethodologyCatalogService


class AmbitComponentsController(BaseController):
    model = AmbitComponent
    prefix = "ambit-components"
    read_policy = AccessPolicy.AUTHENTICATED
    read_all_policy = AccessPolicy.AUTHENTICATED
    create_policy = AccessPolicy.ADMIN
    update_policy = AccessPolicy.ADMIN
    delete_policy = AccessPolicy.ADMIN
    service_class = MethodologyCatalogService
    create_schema = AmbitComponentCreate
    update_schema = AmbitComponentUpdate
