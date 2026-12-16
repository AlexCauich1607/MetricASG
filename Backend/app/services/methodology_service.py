from fastapi import HTTPException

from ..models.ambit_model import Ambit
from ..models.indicator_answer_model import IndicatorAnswer
from ..models.indicator_model import Indicator
from ..models.maturity_level_model import MaturityLevel
from ..models.methodology_model import Methodology, MethodologyStatus
from .audit_service import AuditService

class MethodologyService:
    def __init__(self, db):
        self.db = db

    def read_all(self, limit: int = 100, offset: int = 0):
        return (
            self.db.query(Methodology)
            .order_by(Methodology.id.asc())
            .offset(max(0, int(offset)))
            .limit(max(1, min(100, int(limit))))
            .all()
        )

    def read(self, methodology_id: int):
        return (
            self.db.query(Methodology)
            .filter(Methodology.id == methodology_id)
            .first()
        )

    def create(self, data: dict, *, actor_id: int):
        if "is_bootstrap" in data:
            raise HTTPException(
                status_code=422,
                detail="is_bootstrap cannot be set manually",
            )

        name = data.get("name")
        version = data.get("version")

        if not name or not version:
            raise HTTPException(
                status_code=422,
                detail="Name and version are required",
            )

        existing = (
            self.db.query(Methodology)
            .filter(Methodology.version == version)
            .first()
        )

        if existing:
            raise HTTPException(
                status_code=409,
                detail="Methodology version already exists",
            )

        methodology = Methodology(
            name=name,
            version=version,
            status=MethodologyStatus.DRAFT,
            is_active=False,
            is_bootstrap=False,
        )

        try:
            self.db.add(methodology)
            self.db.flush()

            AuditService.record(
                db=self.db,
                action="methodology.created",
                resource_type="methodology",
                resource_id=methodology.id,
                actor_id=actor_id,
                context={
                    "version": methodology.version,
                },
            )

            self.db.commit()
        except Exception:
            self.db.rollback()
            raise

        self.db.refresh(methodology)
        return methodology

    def update(
        self,
        methodology_id: int,
        data: dict,
        *,
        actor_id: int,
    ):
        methodology = self.get_or_error(methodology_id)

        if methodology.status != MethodologyStatus.DRAFT:
            raise HTTPException(
                status_code=409,
                detail="Only draft methodologies can be edited",
            )

        allowed_fields = {"name", "version"}

        invalid_fields = set(data) - allowed_fields

        if invalid_fields:
            raise HTTPException(
                status_code=422,
                detail=(
                    "Only name and version can be updated "
                    "directly"
                ),
            )

        if "version" in data:
            existing = (
                self.db.query(Methodology)
                .filter(
                    Methodology.version == data["version"],
                    Methodology.id != methodology.id,
                )
                .first()
            )

            if existing:
                raise HTTPException(
                    status_code=409,
                    detail="Methodology version already exists",
                )

        changed_fields = [
            key
            for key, value in data.items()
            if getattr(methodology, key) != value
        ]

        try:
            for key, value in data.items():
                setattr(methodology, key, value)

            if changed_fields:
                AuditService.record(
                    db=self.db,
                    action="methodology.updated",
                    resource_type="methodology",
                    resource_id=methodology.id,
                    actor_id=actor_id,
                    context={
                        "changed_fields": sorted(changed_fields),
                    },
                )

            self.db.commit()
        except Exception:
            self.db.rollback()
            raise

        self.db.refresh(methodology)
        return methodology


    def publish(self, methodology_id: int, *, actor_id: int):
        methodology = self.get_or_error(methodology_id)

        if methodology.status != MethodologyStatus.DRAFT:
            raise HTTPException(
                status_code=409,
                detail="Only draft methodologies can be published",
            )

        self._validate_structural_readiness(methodology)

        try:
            methodology.status = MethodologyStatus.PUBLISHED

            AuditService.record(
                db=self.db,
                action="methodology.published",
                resource_type="methodology",
                resource_id=methodology.id,
                actor_id=actor_id,
                context={
                    "status": MethodologyStatus.PUBLISHED.value,
                },
            )

            self.db.commit()
        except Exception:
            self.db.rollback()
            raise

        self.db.refresh(methodology)
        return methodology


    def activate(self, methodology_id: int, *, actor_id: int):
        methodology = self.get_or_error(methodology_id)

        if methodology.status != MethodologyStatus.PUBLISHED:
            raise HTTPException(
                status_code=409,
                detail="Only published methodologies can be activated",
            )

        self._validate_structural_readiness(methodology)

        try:
            (
                self.db.query(Methodology)
                .filter(
                    Methodology.is_active.is_(True),
                    Methodology.id != methodology.id,
                )
                .update(
                    {Methodology.is_active: False},
                    synchronize_session=False,
                )
            )

            self.db.flush()

            methodology.is_active = True

            AuditService.record(
                db=self.db,
                action="methodology.activated",
                resource_type="methodology",
                resource_id=methodology.id,
                actor_id=actor_id,
                context={
                    "is_active": True,
                    "version": methodology.version,
                },
            )

            self.db.commit()
        except Exception:
            self.db.rollback()
            raise

        self.db.refresh(methodology)
        return methodology

    def archive(self, methodology_id: int, *, actor_id: int):
        methodology = self.get_or_error(methodology_id)

        if methodology.status != MethodologyStatus.PUBLISHED:
            raise HTTPException(
                status_code=409,
                detail="Only published methodologies can be archived",
            )

        if methodology.is_active:
            raise HTTPException(
                status_code=409,
                detail=(
                    "The active methodology cannot be archived. "
                    "Activate another methodology first"
                ),
            )

        try:
            methodology.status = MethodologyStatus.ARCHIVED

            AuditService.record(
                db=self.db,
                action="methodology.archived",
                resource_type="methodology",
                resource_id=methodology.id,
                actor_id=actor_id,
                context={
                    "status": MethodologyStatus.ARCHIVED.value,
                    "version": methodology.version,
                },
            )

            self.db.commit()
        except Exception:
            self.db.rollback()
            raise

        self.db.refresh(methodology)
        return methodology

    def get_active(self):
        methodologies = (
            self.db.query(Methodology)
            .filter(
                Methodology.status == MethodologyStatus.PUBLISHED,
                Methodology.is_active.is_(True),
            )
            .all()
        )

        if not methodologies:
            raise HTTPException(
                status_code=409,
                detail="No active methodology is configured",
            )

        if len(methodologies) > 1:
            raise HTTPException(
                status_code=500,
                detail="Multiple active methodologies are configured",
            )

        return methodologies[0]

    def _validate_structural_readiness(self, methodology: Methodology) -> None:
        """Ensure a methodology has the minimum structure required for evaluation."""
        ambits = (
            self.db.query(Ambit)
            .filter(Ambit.methodology_id == methodology.id)
            .all()
        )
        if not ambits:
            raise HTTPException(
                status_code=409,
                detail=(
                    "Methodology must define at least one ambit "
                    "before publishing or activating"
                ),
            )

        ambit_ids = [ambit.id for ambit in ambits]
        indicators = (
            self.db.query(Indicator)
            .filter(Indicator.ambit_id.in_(ambit_ids))
            .all()
        )
        if not indicators:
            raise HTTPException(
                status_code=409,
                detail=(
                    "Methodology must define at least one indicator "
                    "before publishing or activating"
                ),
            )

        maturity_levels = (
            self.db.query(MaturityLevel)
            .filter(MaturityLevel.methodology_id == methodology.id)
            .order_by(MaturityLevel.min_score.asc())
            .all()
        )
        if not maturity_levels:
            raise HTTPException(
                status_code=409,
                detail=(
                    "Methodology must define at least one maturity level "
                    "before publishing or activating"
                ),
            )

        for level in maturity_levels:
            if level.min_score > level.max_score:
                raise HTTPException(
                    status_code=409,
                    detail="Maturity level score range is invalid",
                )

        last_index = len(maturity_levels) - 1
        for level in maturity_levels:
            score = level.value
            covered = any(
                (
                    candidate.min_score <= score <= candidate.max_score
                    if idx == last_index
                    else candidate.min_score <= score < candidate.max_score
                )
                for idx, candidate in enumerate(maturity_levels)
            )
            if not covered:
                raise HTTPException(
                    status_code=409,
                    detail=(
                        "Maturity level values must be covered by "
                        "configured score ranges"
                    ),
                )

        min_value = min(level.value for level in maturity_levels)
        max_value = max(level.value for level in maturity_levels)
        covered_up_to = maturity_levels[0].max_score
        for level in maturity_levels[1:]:
            if (
                level.min_score > covered_up_to
                and covered_up_to <= max_value
                and level.min_score >= min_value
            ):
                raise HTTPException(
                    status_code=409,
                    detail=(
                        "Maturity level score ranges must be contiguous "
                        "without gaps"
                    ),
                )
            if level.max_score > covered_up_to:
                covered_up_to = level.max_score

        indicator_ids = [indicator.id for indicator in indicators]
        maturity_level_ids = [level.id for level in maturity_levels]
        answered_indicator_ids = {
            row[0]
            for row in (
                self.db.query(IndicatorAnswer.indicator_id)
                .filter(
                    IndicatorAnswer.indicator_id.in_(indicator_ids),
                    IndicatorAnswer.maturity_level_id.in_(maturity_level_ids),
                )
                .all()
            )
        }
        if set(indicator_ids) - answered_indicator_ids:
            raise HTTPException(
                status_code=409,
                detail=(
                    "Every indicator must have at least one valid answer "
                    "before publishing or activating"
                ),
            )

    def get_or_error(self, methodology_id: int):
        methodology = self.read(methodology_id)

        if not methodology:
            raise HTTPException(
                status_code=404,
                detail="Methodology not found",
            )

        return methodology