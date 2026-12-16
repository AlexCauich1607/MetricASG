"""Read-only, authorized snapshot for the corporate report."""
from datetime import datetime, timezone
from zoneinfo import ZoneInfo
from sqlalchemy import and_, or_
from app.core.config import settings
from app.models.evaluation_model import Evaluation, EvaluationStatus
from app.models.company_membership_model import CompanyMembership, CompanyMembershipStatus
from app.models.company_sector_model import CompanySector
from app.models.company_sizes_model import CompanySize
from app.models.ambit_model import Ambit
from app.models.indicator_model import Indicator
from app.models.evaluation_indicator_response_model import EvaluationIndicatorResponse
from app.models.maturity_level_model import MaturityLevel
from app.models.ai_recommendation_model import AIRecommendation
from app.services.evaluations_service import EvaluationService
from app.services.improvement_action_service import ImprovementActionService
from app.services.benchmark_service import BenchmarkService
from app.reports.presentation import build_context


class AsgReportService:
    def __init__(self, db):
        self.db = db

    def collect(self, evaluation_id: int, user_id: int) -> dict:
        service = ImprovementActionService(self.db)
        e = service.get_evaluation_or_error(evaluation_id, user_id)
        service.validate_evaluation_completed(e)
        result = EvaluationService(self.db).get_results_by_id(e.id, user_id)
        company = e.company
        methodology = e.methodology
        levels = sorted(methodology.maturity_levels, key=lambda l:l.min_score)
        all_levels = {l.id:l.name for l in self.db.query(MaturityLevel).all()}
        membership = self.db.query(CompanyMembership).filter_by(company_id=e.company_id,user_id=user_id,status=CompanyMembershipStatus.ACTIVE).one()
        catalog = {}
        responses = {r.indicator_id:r for r in e.indicator_responses}
        for ambit in sorted(methodology.ambits,key=lambda a:a.id):
            for index, indicator in enumerate(sorted(ambit.indicators,key=lambda i:i.id),1):
                r=responses.get(indicator.id)
                level=next((l for l in levels if r is not None and l.id==r.maturity_level_id),None)
                catalog[indicator.id]=dict(id=indicator.id,indicator_id=indicator.id,ambit_id=ambit.id,ambit_letter=ambit.letter,ambit_name=ambit.name,ambit_color=ambit.color,code=f'{ambit.letter}{index:02d}',title=getattr(indicator,'title',None),question=indicator.question,score=r.score if r else None,maturity=level.name if level else None,maturity_color=level.color if level else None)
        history=[]
        for item in self.db.query(Evaluation).filter(Evaluation.company_id==e.company_id,Evaluation.status==EvaluationStatus.COMPLETED,or_(Evaluation.date<e.date,and_(Evaluation.date==e.date,Evaluation.id<e.id))).order_by(Evaluation.date,Evaluation.id).all():
            history.append(dict(evaluation_id=item.id,date=item.date,company_id=item.company_id,status='COMPLETED',methodology_id=item.methodology_id,version=str(item.methodology.version),global_score=item.global_score,global_maturity=all_levels.get(item.global_maturity_level_id),ambits={s.ambit_id:dict(score=s.score,maturity=all_levels.get(s.maturity_level_id)) for s in item.ambit_scores}))
        benchmark=dict(available=False,methodology_id=e.methodology_id,global_average=None,ambits=[])
        if company.sector_id is not None and company.size_id is not None:
            benchmark=BenchmarkService(self.db).get_aggregated_results(company.id,e.methodology_id,company.sector_id,company.size_id)
        recommendations=[]
        role=membership.role.value
        if role in ('COMPANY_ADMIN','ASG_MANAGER','ADMIN'):
            for r in self.db.query(AIRecommendation).filter_by(evaluation_id=e.id).order_by(AIRecommendation.id).all():
                if r.status.value in ('PENDING','ACCEPTED') and r.indicator_id in catalog:
                    recommendations.append(dict(id=r.id,evaluation_id=e.id,indicator_id=r.indicator_id,title=r.title,description=r.description,gap_description=r.gap_description,justification=r.justification,priority=r.priority.value,status=r.status.value,improvement_action_id=r.improvement_action_id))
        actions=[dict(id=a.id,indicator_id=a.indicator_id,title=a.title,gap_description=a.gap_description,description=a.description,priority=a.priority.value,responsible=a.responsible,target_date=a.target_date.isoformat(),status=a.status.value) for a in service.list_actions(e.id,user_id)]
        sector=self.db.get(CompanySector,company.sector_id) if company.sector_id is not None else None
        size=self.db.get(CompanySize,company.size_id) if company.size_id is not None else None
        generated_at_utc = datetime.now(timezone.utc)
        operational_tz = ZoneInfo(settings.reminder_timezone)
        operational_now = generated_at_utc.astimezone(operational_tz)
        eval_date_local = (
            e.date.astimezone(operational_tz)
            if e.date is not None and e.date.tzinfo is not None
            else e.date
        )
        data=dict(evaluation_id=e.id,evaluation_date=e.date,generated_at=generated_at_utc,company_id=company.id,company=company.name,methodology_id=e.methodology_id,methodology_version=methodology.version,global_score=result['global_score'],global_maturity=result['global_maturity_level'],ambits=result['ambits'],history=history,benchmark=benchmark,recommendations=recommendations,role=role,indicator_catalog=catalog,actions=actions,maturity_levels=[dict(name=l.name,minimum=l.min_score,maximum=l.max_score,color=l.color) for l in levels])
        return dict(build_context(data), title='Reporte corporativo ASG', company=company.name, evaluation_id=f'{e.id:03d}', evaluation_date=eval_date_local.strftime('%d/%m/%Y'), methodology=f'{methodology.name} · {methodology.version}', generated_date=operational_now.strftime('%d/%m/%Y'), year=str(operational_now.year), sector=sector.name if sector else None, size=size.name if size else None)
