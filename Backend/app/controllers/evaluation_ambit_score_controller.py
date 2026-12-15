from app.controllers.base_controller import AccessPolicy, BaseController
from app.models.evaluation_ambit_score_model import EvaluationAmbitScore

class EvaluationAmbitScoresController(BaseController):
    model = EvaluationAmbitScore
    prefix = "evaluation-ambit-scores"
    read_policy = AccessPolicy.ADMIN
    read_all_policy = AccessPolicy.ADMIN
    create_policy = AccessPolicy.DENY
    update_policy = AccessPolicy.DENY
    delete_policy = AccessPolicy.DENY
    
 