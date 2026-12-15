from app.controllers.base_controller import AccessPolicy, BaseController
from app.models.evaluation_indicator_response_model import EvaluationIndicatorResponse

class EvaluationIndicatorResponseController(BaseController):
    model = EvaluationIndicatorResponse
    prefix = "evaluation-indicator-response"
    read_policy = AccessPolicy.ADMIN
    read_all_policy = AccessPolicy.ADMIN
    create_policy = AccessPolicy.DENY
    update_policy = AccessPolicy.DENY
    delete_policy = AccessPolicy.DENY
