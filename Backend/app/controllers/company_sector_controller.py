from ..controllers.base_controller import AccessPolicy, BaseController
from ..models.company_sector_model import CompanySector

class CompanySectorController(BaseController):
    model = CompanySector
    prefix = "company-sectors"
    read_policy = AccessPolicy.AUTHENTICATED
    read_all_policy = AccessPolicy.AUTHENTICATED
    create_policy = AccessPolicy.ADMIN
    update_policy = AccessPolicy.ADMIN
    delete_policy = AccessPolicy.ADMIN