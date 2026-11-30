from .user_controller import UsersController
from .ambit_controller import AmbitsController
from .ambit_component_controller import AmbitComponentsController
from .indicator_controller import IndicatorsController
from .maturity_level_controller import MaturityLevelsController
from .indicator_answer_controller import IndicatorAnswersController
from .evaluation_controller import EvaluationsController
from .evaluation_ambit_score_controller import EvaluationAmbitScoresController
from .evaluation_indicator_response_controller import EvaluationIndicatorResponseController
from .feedback_ambit_controller import FeedbackAmbitController
from .maturity_level_score_range_controller import MaturityLevelsScoreRankController
from .auth_controller import AuthController
from .admin_controller import AdminController
from .company_sector_controller import CompanySectorController
from .company_size_controller import CompanySizeController
from .company_relationship_controller import CompanyRelationshipController
from .methodology_controller import MethodologiesController
from .evidence_controller import EvidenceController
from .improvement_action_controller import ImprovementActionController
from .notification_controller import NotificationController
from .company_invitation_controller import CompanyInvitationController
from .company_membership_controller import CompanyMembershipController
from .benchmark_controller import BenchmarkController
controllers = [
    UsersController(),
    AmbitsController(),
    AmbitComponentsController(),
    IndicatorsController(),
    MaturityLevelsController(),
    IndicatorAnswersController(),
    EvaluationsController(),
    EvaluationAmbitScoresController(),
    EvaluationIndicatorResponseController(),
    FeedbackAmbitController(),
    MaturityLevelsScoreRankController(),
    AuthController(),
    AdminController(),
    CompanySectorController(),
    CompanySizeController(),
    CompanyRelationshipController(),
    MethodologiesController(),
    EvidenceController(),
    ImprovementActionController(),
    NotificationController(),
    CompanyInvitationController(),
    CompanyMembershipController(),
    BenchmarkController()
]
