from app.controllers.base_controller import AccessPolicy, BaseController
from app.models.indicator_answer_model import IndicatorAnswer
from app.services.methodology_catalog_service import MethodologyCatalogService

class IndicatorAnswersController(BaseController):
    model = IndicatorAnswer
    prefix = "indicator-answers"
    read_policy = AccessPolicy.AUTHENTICATED
    read_all_policy = AccessPolicy.AUTHENTICATED
    create_policy = AccessPolicy.ADMIN
    update_policy = AccessPolicy.ADMIN
    delete_policy = AccessPolicy.ADMIN
    service_class = MethodologyCatalogService