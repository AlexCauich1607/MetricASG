from app.controllers.base_controller import AccessPolicy, BaseController
from app.models.ambit_model import Ambit
from app.services.methodology_catalog_service import MethodologyCatalogService

class AmbitsController(BaseController):
    model = Ambit
    prefix = "ambits"
    read_policy = AccessPolicy.AUTHENTICATED
    read_all_policy = AccessPolicy.AUTHENTICATED
    create_policy = AccessPolicy.ADMIN
    update_policy = AccessPolicy.ADMIN
    delete_policy = AccessPolicy.ADMIN
    service_class = MethodologyCatalogService
