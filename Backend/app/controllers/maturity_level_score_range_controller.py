from app.controllers.base_controller import AccessPolicy, BaseController
from app.models.maturity_level_score_range_model import MaturityLevelScoreRange
from app.services.methodology_catalog_service import MethodologyCatalogService

class MaturityLevelsScoreRankController(BaseController):
    model = MaturityLevelScoreRange
    prefix = "maturity-levels-score-range"
    read_policy = AccessPolicy.AUTHENTICATED
    read_all_policy = AccessPolicy.AUTHENTICATED
    create_policy = AccessPolicy.ADMIN
    update_policy = AccessPolicy.ADMIN
    delete_policy = AccessPolicy.ADMIN
    service_class = MethodologyCatalogService
    