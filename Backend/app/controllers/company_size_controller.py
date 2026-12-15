from ..controllers.base_controller import AccessPolicy, BaseController
from ..models.company_sizes_model import CompanySize

class CompanySizeController(BaseController):
    model = CompanySize
    prefix = "company-sizes"
    read_policy = AccessPolicy.AUTHENTICATED
    read_all_policy = AccessPolicy.AUTHENTICATED
    create_policy = AccessPolicy.ADMIN
    update_policy = AccessPolicy.ADMIN
    delete_policy = AccessPolicy.ADMIN