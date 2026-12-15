from app.controllers.base_controller import AccessPolicy, BaseController
from app.models.feedback_ambit_model import FeedbackAmbit
from app.services.methodology_catalog_service import MethodologyCatalogService

class FeedbackAmbitController(BaseController):
    model = FeedbackAmbit
    prefix = "feedback-ambit"
    read_policy = AccessPolicy.AUTHENTICATED
    read_all_policy = AccessPolicy.AUTHENTICATED
    create_policy = AccessPolicy.ADMIN
    update_policy = AccessPolicy.ADMIN
    delete_policy = AccessPolicy.ADMIN
    service_class = MethodologyCatalogService