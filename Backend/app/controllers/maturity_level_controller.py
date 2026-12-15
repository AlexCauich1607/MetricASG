from app.controllers.base_controller import AccessPolicy, BaseController
from app.models.maturity_level_model import MaturityLevel
from app.services.methodology_catalog_service import MethodologyCatalogService

class MaturityLevelsController(BaseController):
    model = MaturityLevel
    prefix = "maturity-levels"
    read_policy = AccessPolicy.AUTHENTICATED
    read_all_policy = AccessPolicy.AUTHENTICATED
    create_policy = AccessPolicy.ADMIN
    update_policy = AccessPolicy.ADMIN
    delete_policy = AccessPolicy.ADMIN
    service_class = MethodologyCatalogService
