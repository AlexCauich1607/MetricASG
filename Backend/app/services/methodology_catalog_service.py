from fastapi import HTTPException
from sqlalchemy.exc import IntegrityError
from app.models.ambit_component_model import AmbitComponent

from app.models.ambit_model import Ambit
from app.models.feedback_ambit_model import FeedbackAmbit
from app.models.indicator_answer_model import IndicatorAnswer
from app.models.indicator_model import Indicator
from app.models.maturity_level_model import MaturityLevel
from app.models.maturity_level_score_range_model import MaturityLevelScoreRange
from app.models.methodology_model import Methodology, MethodologyStatus
from app.services.base_service import BaseService
from app.services.audit_service import AuditService

class MethodologyCatalogService(BaseService):
    requires_actor = True

    def read_all(
        self,
        filters=None,
        order_by=None,
        order_dir="asc",
        limit: int = 100,
        offset: int = 0,
    ):
        if self.model is AmbitComponent and not order_by:
            from app.services.base_service import MAX_READ_ALL_LIMIT

            bounded_limit = max(1, min(int(limit), MAX_READ_ALL_LIMIT))
            bounded_offset = max(0, int(offset))
            query = self.db.query(self.model)
            table_columns = self.model.__table__.columns
            if filters:
                for field, value in filters.items():
                    if value is not None and field in table_columns:
                        column = getattr(self.model, field)
                        if isinstance(value, (list, tuple, set)):
                            query = query.filter(column.in_(value))
                        elif isinstance(value, str):
                            query = query.filter(column.ilike(f"{value}%"))
                        else:
                            query = query.filter(column == value)
            return (
                query.order_by(
                    AmbitComponent.display_order.asc(),
                    AmbitComponent.id.asc(),
                )
                .offset(bounded_offset)
                .limit(bounded_limit)
                .all()
            )

        return super().read_all(
            filters=filters,
            order_by=order_by,
            order_dir=order_dir,
            limit=limit,
            offset=offset,
        )

    def create(self, data: dict, actor_id: int):
        data = self._validate_component_payload(data, creating=True)
        methodology_id = self._methodology_id_from_data(data)
        self._ensure_draft(methodology_id)

        try:
            obj = self.model(**data)
            self.db.add(obj)
            self.db.flush()

            AuditService.record(
                db=self.db,
                action="methodology_catalog.created",
                resource_type=self.model.__tablename__,
                resource_id=obj.id,
                actor_id=actor_id,
                context={
                    "methodology_id": methodology_id,
                },
            )

            self.db.commit()
            self.db.refresh(obj)

            return obj

        except IntegrityError as exc:
            self.db.rollback()
            self._raise_component_integrity_error(exc)
            raise

        except Exception:
            self.db.rollback()
            raise

    def update(self, item_id: int, data: dict, actor_id: int):
        obj = self.read(item_id)

        if not obj:
            return None

        current_methodology_id = self._methodology_id_from_object(obj)
        self._ensure_draft(current_methodology_id)

        data = self._validate_component_payload(data)

        if isinstance(obj, AmbitComponent):
            if data.get("ambit_id", obj.ambit_id) != obj.ambit_id:
                raise HTTPException(
                    409,
                    "Components cannot be moved between ambits",
                )

        candidate_data = self._build_candidate_data(obj, data)
        target_methodology_id = self._methodology_id_from_data(candidate_data)

        if target_methodology_id != current_methodology_id:
            raise HTTPException(
                status_code=409,
                detail=(
                    "Catalog records cannot be moved between "
                    "methodologies"
                ),
            )

        try:
            for key, value in data.items():
                setattr(obj, key, value)

            self.db.flush()

            AuditService.record(
                db=self.db,
                action="methodology_catalog.updated",
                resource_type=self.model.__tablename__,
                resource_id=obj.id,
                actor_id=actor_id,
                context={
                    "methodology_id": current_methodology_id,
                },
            )

            self.db.commit()
            self.db.refresh(obj)

            return obj

        except IntegrityError as exc:
            self.db.rollback()
            self._raise_component_integrity_error(exc)
            raise

        except Exception:
            self.db.rollback()
            raise

    def delete(self, item_id: int, actor_id: int):
        obj = self.read(item_id)

        if not obj:
            return None

        methodology_id = self._methodology_id_from_object(obj)
        self._ensure_draft(methodology_id)

        try:
            self.db.delete(obj)
            self.db.flush()

            AuditService.record(
                db=self.db,
                action="methodology_catalog.deleted",
                resource_type=self.model.__tablename__,
                resource_id=item_id,
                actor_id=actor_id,
                context={
                    "methodology_id": methodology_id,
                },
            )

            self.db.commit()

            return True

        except IntegrityError as exc:
            self.db.rollback()
            self._raise_component_integrity_error(exc)
            raise

        except Exception:
            self.db.rollback()
            raise

    def _ensure_draft(self, methodology_id: int):
        methodology = (
            self.db.query(Methodology)
            .filter(Methodology.id == methodology_id)
            .populate_existing()
            .with_for_update()
            .first()
        )

        if not methodology:
            raise HTTPException(
                status_code=404,
                detail="Methodology not found",
            )

        if methodology.status != MethodologyStatus.DRAFT:
            raise HTTPException(
                status_code=409,
                detail=(
                    "Only catalogs from draft methodologies "
                    "can be modified"
                ),
            )

    def _methodology_id_from_object(self, obj):
        if isinstance(obj, (Ambit, MaturityLevel)):
            return obj.methodology_id

        if isinstance(obj, (Indicator, AmbitComponent)):
            ambit = self._get_ambit(obj.ambit_id)
            return ambit.methodology_id

        if isinstance(obj, IndicatorAnswer):
            return self._validate_answer_references(
                obj.indicator_id,
                obj.maturity_level_id,
            )

        if isinstance(obj, FeedbackAmbit):
            return self._validate_feedback_references(
                obj.ambit_id,
                obj.maturity_level_id,
            )

        if isinstance(obj, MaturityLevelScoreRange):
            maturity = self._get_maturity_level(
                obj.maturity_level_id
            )
            return maturity.methodology_id

        raise HTTPException(
            status_code=500,
            detail="Unsupported methodology catalog model",
        )

    def _methodology_id_from_data(self, data: dict):
        if self.model in (Ambit, MaturityLevel):
            methodology_id = data.get("methodology_id")

            if methodology_id is None:
                raise HTTPException(
                    status_code=422,
                    detail="methodology_id is required",
                )

            return methodology_id

        if self.model is AmbitComponent:
            ambit = self._get_ambit(data.get("ambit_id"))
            return ambit.methodology_id

        if self.model is Indicator:
            ambit = self._get_ambit(data.get("ambit_id"))

            component_id = data.get("component_id")

            if component_id is not None:
                component = self._get_component(component_id)

                if component.ambit_id != ambit.id:
                    raise HTTPException(
                        409,
                        "Indicator and component must belong to the same ambit",
                    )

            return ambit.methodology_id

        if self.model is IndicatorAnswer:
            return self._validate_answer_references(
                data.get("indicator_id"),
                data.get("maturity_level_id"),
            )

        if self.model is FeedbackAmbit:
            return self._validate_feedback_references(
                data.get("ambit_id"),
                data.get("maturity_level_id"),
            )

        if self.model is MaturityLevelScoreRange:
            maturity = self._get_maturity_level(
                data.get("maturity_level_id")
            )
            return maturity.methodology_id

        raise HTTPException(
            status_code=500,
            detail="Unsupported methodology catalog model",
        )

    def _build_candidate_data(self, obj, data: dict):
        if isinstance(obj, Ambit):
            current = {
                "methodology_id": obj.methodology_id,
            }

        elif isinstance(obj, MaturityLevel):
            current = {
                "methodology_id": obj.methodology_id,
            }

        elif isinstance(obj, AmbitComponent):
            current = {
                "ambit_id": obj.ambit_id,
            }

        elif isinstance(obj, Indicator):
            current = {
                "ambit_id": obj.ambit_id,
                "component_id": obj.component_id,
            }

        elif isinstance(obj, IndicatorAnswer):
            current = {
                "indicator_id": obj.indicator_id,
                "maturity_level_id": obj.maturity_level_id,
            }

        elif isinstance(obj, FeedbackAmbit):
            current = {
                "ambit_id": obj.ambit_id,
                "maturity_level_id": obj.maturity_level_id,
            }

        elif isinstance(obj, MaturityLevelScoreRange):
            current = {
                "maturity_level_id": obj.maturity_level_id,
            }

        else:
            current = {}

        current.update(data)
        return current

    def _get_ambit(self, ambit_id: int):
        if ambit_id is None:
            raise HTTPException(
                status_code=422,
                detail="ambit_id is required",
            )

        ambit = (
            self.db.query(Ambit)
            .filter(Ambit.id == ambit_id)
            .first()
        )

        if not ambit:
            raise HTTPException(404, "Ambit not found")

        return ambit

    def _get_indicator(self, indicator_id: int):
        if indicator_id is None:
            raise HTTPException(
                status_code=422,
                detail="indicator_id is required",
            )

        indicator = (
            self.db.query(Indicator)
            .filter(Indicator.id == indicator_id)
            .first()
        )

        if not indicator:
            raise HTTPException(404, "Indicator not found")

        return indicator

    def _get_maturity_level(self, maturity_level_id: int):
        if maturity_level_id is None:
            raise HTTPException(
                status_code=422,
                detail="maturity_level_id is required",
            )

        maturity = (
            self.db.query(MaturityLevel)
            .filter(MaturityLevel.id == maturity_level_id)
            .first()
        )

        if not maturity:
            raise HTTPException(
                status_code=404,
                detail="Maturity level not found",
            )

        return maturity

    def _validate_answer_references(
        self,
        indicator_id: int,
        maturity_level_id: int,
    ):
        indicator = self._get_indicator(indicator_id)
        ambit = self._get_ambit(indicator.ambit_id)
        maturity = self._get_maturity_level(maturity_level_id)

        if ambit.methodology_id != maturity.methodology_id:
            raise HTTPException(
                status_code=409,
                detail=(
                    "Indicator and maturity level belong to "
                    "different methodologies"
                ),
            )

        return ambit.methodology_id

    def _validate_feedback_references(
        self,
        ambit_id: int,
        maturity_level_id: int,
    ):
        ambit = self._get_ambit(ambit_id)
        maturity = self._get_maturity_level(maturity_level_id)

        if ambit.methodology_id != maturity.methodology_id:
            raise HTTPException(
                status_code=409,
                detail=(
                    "Ambit and maturity level belong to "
                    "different methodologies"
                ),
            )

        return ambit.methodology_id


    def _validate_component_payload(
        self,
        data: dict,
        *,
        creating: bool = False,
    ):
        if self.model not in (AmbitComponent, Indicator):
            return data

        data = dict(data)

        if self.model is AmbitComponent:
            allowed = {
                "ambit_id",
                "name",
                "description",
                "display_order",
            }
            required = {"ambit_id", "name"} if creating else set()
        else:
            allowed = {
                "ambit_id",
                "question",
                "title",
                "component_id",
            }
            required = {"ambit_id"} if creating else set()

        unexpected = set(data) - allowed

        if unexpected:
            raise HTTPException(
                422,
                "Unsupported fields: " + ", ".join(sorted(unexpected)),
            )

        missing = required - set(data)

        if missing:
            raise HTTPException(
                422,
                "Required fields: " + ", ".join(sorted(missing)),
            )

        for field in ("ambit_id", "component_id"):
            if field not in data:
                continue

            value = data[field]

            if field == "component_id" and value is None:
                continue

            if type(value) is not int or not 1 <= value <= 2147483647:
                raise HTTPException(
                    422,
                    f"{field} must be a positive integer",
                )

        if "name" in data:
            name = data["name"]

            if not isinstance(name, str):
                raise HTTPException(422, "Invalid component name")

            name = name.strip()

            if not name or len(name) > 150:
                raise HTTPException(
                    422,
                    "Component name must contain 1 to 150 characters",
                )

            data["name"] = name

        if "display_order" in data:
            order = data["display_order"]

            if type(order) is not int or not 0 <= order <= 2147483647:
                raise HTTPException(
                    422,
                    "display_order must be a non-negative integer",
                )

        for field in ("description", "question", "title"):
            if field not in data or data[field] is None:
                continue

            if not isinstance(data[field], str):
                raise HTTPException(
                    422,
                    f"{field} must be text",
                )

        if "title" in data and data["title"] is not None:
            title = data["title"].strip()

            if len(title) > 255:
                raise HTTPException(
                    422,
                    "Indicator title cannot exceed 255 characters",
                )

            data["title"] = title or None

        return data

    def _get_component(self, component_id: int):
        component = (
            self.db.query(AmbitComponent)
            .filter(AmbitComponent.id == component_id)
            .first()
        )

        if not component:
            raise HTTPException(404, "Component not found")

        return component

    def _raise_component_integrity_error(self, exc):
        diagnostic = getattr(exc.orig, "diag", None)
        constraint = getattr(diagnostic, "constraint_name", None)

        messages = {
            "uq_ambit_components_ambit_name": (
                409,
                "Component name already exists in this ambit",
            ),
            "fk_indicators_component_ambit": (
                409,
                "Component association conflicts with existing indicators",
            ),
            "ck_ambit_components_name_not_empty": (
                422,
                "Component name cannot be empty",
            ),
            "ck_ambit_components_display_order": (
                422,
                "Invalid component display order",
            ),
        }

        if constraint in messages:
            status, detail = messages[constraint]
            raise HTTPException(status, detail) from exc
