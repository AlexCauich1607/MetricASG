
from datetime import datetime, date
from concurrent.futures import ThreadPoolExecutor
from threading import Barrier
from uuid import uuid4

from sqlalchemy import create_engine, text
from sqlalchemy.orm import Session

import pytest
from fastapi import HTTPException
from sqlalchemy import select

from app.models.ai_recommendation_model import (
    AIRecommendation,
    AIRecommendationStatus,
)
from app.models.ai_recommendation_request import AIRecommendationRequest
from app.models.ai_recommendation_response import AIRecommendationResponse
from app.models.evaluation_model import EvaluationStatus
from app.services.ai_recommendation_persistence_service import (
    AIRecommendationPersistenceService,
)
from tests.test_evaluation_evidence import create_evidence_data
from unittest.mock import patch

from sqlalchemy.exc import SQLAlchemyError
from app.models.audit_log_model import AuditLog
from app.services.audit_service import AuditService

def build_context(evaluation):
    return AIRecommendationRequest.model_validate(
        {
            "evaluation": {
                "id": evaluation.id,
                "date": datetime(2026, 11, 17),
                "methodology": {
                    "id": evaluation.methodology_id,
                    "name": "Metodología ASG",
                    "version": "1.0",
                },
            },
            "global_result": {
                "score": 7.8,
                "maturity_level": "Nivel de prueba",
            },
            "ambits": [
                {
                    "id": 1,
                    "name": "Ambiental",
                    "score": 7.2,
                    "maturity_level": "Nivel de prueba",
                }
            ],
            "gaps": [
                {
                    "indicator_id": None,
                    "description": "Falta seguimiento energético",
                    "priority": "HIGH",
                }
            ],
        }
    )


def build_response():
    return AIRecommendationResponse.model_validate(
        {
            "recommendations": [
                {
                    "indicator_id": None,
                    "gap_description": "Falta seguimiento energético",
                    "title": "Monitoreo energético",
                    "description": "Registrar consumos mensuales",
                    "justification": "Atiende la brecha registrada",
                    "priority": "HIGH",
                }
            ]
        }
    )


def prepare_evaluation(db_session):
    data = create_evidence_data(db_session)

    evaluation = data["evaluation"]
    evaluation.status = EvaluationStatus.COMPLETED

    db_session.flush()

    return data


def test_saves_valid_recommendations(db_session):
    data = prepare_evaluation(db_session)
    evaluation = data["evaluation"]

    service = AIRecommendationPersistenceService(db_session)

    saved = service.save_recommendations(
        evaluation_id=evaluation.id,
        user_id=data["user"].id,
        context=build_context(evaluation),
        response=build_response(),
    )

    assert len(saved) == 1

    recommendation = saved[0]

    assert recommendation.id is not None
    assert recommendation.evaluation_id == evaluation.id
    assert recommendation.status == AIRecommendationStatus.PENDING
    assert recommendation.improvement_action_id is None
    assert recommendation.reviewed_by is None

    db_session.expire_all()

    stored = db_session.get(AIRecommendation, recommendation.id)

    assert stored is not None
    assert stored.description == "Registrar consumos mensuales"


def test_saves_empty_recommendation_list(db_session):
    data = prepare_evaluation(db_session)
    evaluation = data["evaluation"]

    service = AIRecommendationPersistenceService(db_session)

    saved = service.save_recommendations(
        evaluation_id=evaluation.id,
        user_id=data["user"].id,
        context=build_context(evaluation),
        response=AIRecommendationResponse(recommendations=[]),
    )

    assert saved == []

    stored = db_session.execute(
        select(AIRecommendation).where(
            AIRecommendation.evaluation_id == evaluation.id
        )
    ).scalars().all()

    assert stored == []


def test_rejects_mismatched_evaluation_context(db_session):
    data = prepare_evaluation(db_session)
    evaluation = data["evaluation"]

    context = build_context(evaluation)
    context.evaluation.id = evaluation.id + 999

    service = AIRecommendationPersistenceService(db_session)

    with pytest.raises(HTTPException) as exc:
        service.save_recommendations(
            evaluation_id=evaluation.id,
            user_id=data["user"].id,
            context=context,
            response=build_response(),
        )

    assert exc.value.status_code == 422


def test_rejects_unauthorized_user(db_session):
    data = prepare_evaluation(db_session)
    evaluation = data["evaluation"]

    # Conservar la evaluación ante el rollback por autorización.
    db_session.commit()

    service = AIRecommendationPersistenceService(db_session)

    with pytest.raises(HTTPException) as exc:
        service.save_recommendations(
            evaluation_id=evaluation.id,
            user_id=data["user"].id + 99999,
            context=build_context(evaluation),
            response=build_response(),
        )

    assert exc.value.status_code == 404


def test_rejects_unregistered_gap(db_session):
    data = prepare_evaluation(db_session)
    evaluation = data["evaluation"]

    response = build_response()
    response.recommendations[0].gap_description = (
        "Brecha no autorizada"
    )

    service = AIRecommendationPersistenceService(db_session)

    with pytest.raises(HTTPException) as exc:
        service.save_recommendations(
            evaluation_id=evaluation.id,
            user_id=data["user"].id,
            context=build_context(evaluation),
            response=response,
        )

    assert exc.value.status_code == 422

    stored = db_session.execute(
        select(AIRecommendation).where(
            AIRecommendation.evaluation_id == evaluation.id
        )
    ).scalars().all()

    assert stored == []


def test_rejects_draft_evaluation(db_session):
    data = create_evidence_data(db_session)
    evaluation = data["evaluation"]

    db_session.commit()

    service = AIRecommendationPersistenceService(db_session)

    with pytest.raises(HTTPException) as exc:
        service.save_recommendations(
            evaluation_id=evaluation.id,
            user_id=data["user"].id,
            context=build_context(evaluation),
            response=build_response(),
        )

    assert exc.value.status_code == 409


def test_rolls_back_when_persistence_fails(db_session):
    data = prepare_evaluation(db_session)
    evaluation = data["evaluation"]

    # Conservar los datos de preparación ante el rollback.
    db_session.commit()

    service = AIRecommendationPersistenceService(db_session)

    with patch.object(
        db_session,
        "flush",
        side_effect=SQLAlchemyError("Simulated database error"),
    ):
        with pytest.raises(SQLAlchemyError):
            service.save_recommendations(
                evaluation_id=evaluation.id,
                user_id=data["user"].id,
                context=build_context(evaluation),
                response=build_response(),
            )

    assert len(db_session.new) == 0

    stored = db_session.execute(
        select(AIRecommendation).where(
            AIRecommendation.evaluation_id == evaluation.id
        )
    ).scalars().all()

    assert stored == []


def test_generation_records_audit_event(db_session):
    data = prepare_evaluation(db_session)
    evaluation = data["evaluation"]
    user = data["user"]

    saved = AIRecommendationPersistenceService(
        db_session
    ).save_recommendations(
        evaluation_id=evaluation.id,
        user_id=user.id,
        context=build_context(evaluation),
        response=build_response(),
    )

    assert len(saved) == 1

    recommendation = saved[0]

    db_session.expire_all()

    events = db_session.execute(
        select(AuditLog).where(
            AuditLog.action == "ai_recommendation.generated",
            AuditLog.resource_type == "ai_recommendation",
            AuditLog.resource_id == recommendation.id,
        )
    ).scalars().all()

    assert len(events) == 1

    event = events[0]

    assert event.actor_id == user.id
    assert event.company_id == evaluation.company_id
    assert event.created_at is not None

    assert event.context == {
        "evaluation_id": evaluation.id,
        "indicator_id": recommendation.indicator_id,
        "gap_description": recommendation.gap_description,
        "title": recommendation.title,
        "description": recommendation.description,
        "justification": recommendation.justification,
        "priority": recommendation.priority.value,
        "status": "PENDING",
    }


def test_empty_generation_does_not_create_audit_events(
    db_session,
):
    data = prepare_evaluation(db_session)
    evaluation = data["evaluation"]

    saved = AIRecommendationPersistenceService(
        db_session
    ).save_recommendations(
        evaluation_id=evaluation.id,
        user_id=data["user"].id,
        context=build_context(evaluation),
        response=AIRecommendationResponse(recommendations=[]),
    )

    assert saved == []

    events = db_session.execute(
        select(AuditLog).where(
            AuditLog.action == "ai_recommendation.generated",
            AuditLog.resource_type == "ai_recommendation",
            AuditLog.company_id == evaluation.company_id,
            AuditLog.context["evaluation_id"].as_integer()
            == evaluation.id,
        )
    ).scalars().all()

    assert events == []


def test_generation_rolls_back_when_audit_fails(
    db_session,
):
    data = prepare_evaluation(db_session)
    evaluation = data["evaluation"]

    # Conservar los registros de preparación ante el rollback.
    db_session.commit()

    service = AIRecommendationPersistenceService(db_session)

    with patch.object(
        AuditService,
        "record",
        side_effect=SQLAlchemyError(
            "Simulated audit persistence error"
        ),
    ):
        with pytest.raises(SQLAlchemyError):
            service.save_recommendations(
                evaluation_id=evaluation.id,
                user_id=data["user"].id,
                context=build_context(evaluation),
                response=build_response(),
            )

    recommendations = db_session.execute(
        select(AIRecommendation).where(
            AIRecommendation.evaluation_id == evaluation.id
        )
    ).scalars().all()

    events = db_session.execute(
        select(AuditLog).where(
            AuditLog.action == "ai_recommendation.generated",
            AuditLog.resource_type == "ai_recommendation",
            AuditLog.company_id == evaluation.company_id,
            AuditLog.context["evaluation_id"].as_integer()
            == evaluation.id,
        )
    ).scalars().all()

    assert recommendations == []
    assert events == []


def save_test_proposals(db_session, data, response=None):
    evaluation = data["evaluation"]

    if response is None:
        response = build_response()

    return AIRecommendationPersistenceService(
        db_session
    ).save_recommendations(
        evaluation_id=evaluation.id,
        user_id=data["user"].id,
        context=build_context(evaluation),
        response=response,
    )


def stored_proposals(db_session, evaluation_id):
    return db_session.execute(
        select(AIRecommendation).where(
            AIRecommendation.evaluation_id == evaluation_id
        )
    ).scalars().all()


def test_repeated_generation_does_not_duplicate_proposals(
    db_session,
):
    data = prepare_evaluation(db_session)

    first = save_test_proposals(db_session, data)
    second = save_test_proposals(db_session, data)

    assert len(first) == 1
    assert second == []

    stored = stored_proposals(
        db_session,
        data["evaluation"].id,
    )

    assert len(stored) == 1
    assert stored[0].id == first[0].id


def test_generation_ignores_case_and_whitespace_duplicates(
    db_session,
):
    data = prepare_evaluation(db_session)

    first = save_test_proposals(db_session, data)

    response = build_response()

    response.recommendations[0].title = (
        "  MONITOREO ENERGÉTICO  "
    )

    response.recommendations[0].description = (
        "Registrar  consumos\nmensuales"
    )

    repeated = save_test_proposals(
        db_session,
        data,
        response,
    )

    assert len(first) == 1
    assert repeated == []

    stored = stored_proposals(
        db_session,
        data["evaluation"].id,
    )

    assert len(stored) == 1
    assert stored[0].title == "Monitoreo energético"
    assert stored[0].description == (
        "Registrar consumos mensuales"
    )


def test_generation_persists_only_new_proposals(
    db_session,
):
    data = prepare_evaluation(db_session)

    first = save_test_proposals(db_session, data)

    response = build_response()

    complementary = response.recommendations[0].model_copy(
        update={
            "title": "Auditoria energetica",
            "description": (
                "Realizar una auditoria anual de eficiencia"
            ),
        }
    )

    response.recommendations.append(complementary)

    second = save_test_proposals(
        db_session,
        data,
        response,
    )

    assert len(first) == 1
    assert len(second) == 1

    assert second[0].title == "Auditoria energetica"

    stored = stored_proposals(
        db_session,
        data["evaluation"].id,
    )

    assert len(stored) == 2


def test_generation_does_not_repeat_accepted_proposal(
    db_session,
):
    from app.models.ai_recommendation_acceptance_request import (
        AIRecommendationAcceptanceRequest,
    )
    from app.services.ai_recommendation_review_service import (
        AIRecommendationReviewService,
    )

    data = prepare_evaluation(db_session)

    first = save_test_proposals(db_session, data)

    proposal_id = first[0].id

    AIRecommendationReviewService(db_session).review(
        evaluation_id=data["evaluation"].id,
        user_id=data["user"].id,
        payload=AIRecommendationAcceptanceRequest(
            decision="ACCEPT",
            recommendation_id=proposal_id,
            responsible="Coordinador ASG",
            target_date=date(2027, 1, 31),
        ),
    )

    repeated = save_test_proposals(db_session, data)

    assert repeated == []

    stored = stored_proposals(
        db_session,
        data["evaluation"].id,
    )

    assert len(stored) == 1
    assert stored[0].id == proposal_id
    assert stored[0].status == (
        AIRecommendationStatus.ACCEPTED
    )
    assert stored[0].improvement_action_id is not None


def test_generation_does_not_repeat_rejected_proposal(
    db_session,
):
    from app.models.ai_recommendation_acceptance_request import (
        AIRecommendationAcceptanceRequest,
    )
    from app.services.ai_recommendation_review_service import (
        AIRecommendationReviewService,
    )

    data = prepare_evaluation(db_session)

    first = save_test_proposals(db_session, data)

    proposal_id = first[0].id

    AIRecommendationReviewService(db_session).review(
        evaluation_id=data["evaluation"].id,
        user_id=data["user"].id,
        payload=AIRecommendationAcceptanceRequest(
            decision="REJECT",
            recommendation_id=proposal_id,
        ),
    )

    repeated = save_test_proposals(db_session, data)

    assert repeated == []

    stored = stored_proposals(
        db_session,
        data["evaluation"].id,
    )

    assert len(stored) == 1
    assert stored[0].id == proposal_id
    assert stored[0].status == (
        AIRecommendationStatus.REJECTED
    )
    assert stored[0].improvement_action_id is None


def test_generation_allows_complementary_proposals(
    db_session,
):
    data = prepare_evaluation(db_session)

    first = save_test_proposals(db_session, data)

    response = build_response()

    response.recommendations[0].title = (
        "Auditoria energetica"
    )

    response.recommendations[0].description = (
        "Identificar oportunidades de eficiencia"
    )

    second = save_test_proposals(
        db_session,
        data,
        response,
    )

    assert len(first) == 1
    assert len(second) == 1

    stored = stored_proposals(
        db_session,
        data["evaluation"].id,
    )

    assert len(stored) == 2


def test_duplicate_generation_does_not_create_audit_events(
    db_session,
):
    data = prepare_evaluation(db_session)

    first = save_test_proposals(db_session, data)
    second = save_test_proposals(db_session, data)

    assert len(first) == 1
    assert second == []

    events = db_session.execute(
        select(AuditLog).where(
            AuditLog.action == "ai_recommendation.generated",
            AuditLog.resource_type == "ai_recommendation",
            AuditLog.company_id
            == data["evaluation"].company_id,
            AuditLog.context["evaluation_id"].as_integer()
            == data["evaluation"].id,
        )
    ).scalars().all()

    assert len(events) == 1
    assert events[0].resource_id == first[0].id


def test_duplicate_filter_uses_current_database_history(
    db_session,
):
    data = prepare_evaluation(db_session)

    stale_context = build_context(data["evaluation"])

    assert stale_context.previous_recommendations == []

    first = save_test_proposals(db_session, data)

    repeated = AIRecommendationPersistenceService(
        db_session
    ).save_recommendations(
        evaluation_id=data["evaluation"].id,
        user_id=data["user"].id,
        context=stale_context,
        response=build_response(),
    )

    assert len(first) == 1
    assert repeated == []

    assert len(
        stored_proposals(
            db_session,
            data["evaluation"].id,
        )
    ) == 1


@pytest.fixture
def isolated_generation_engine():
    from tests.conftest import engine

    if engine.url.database != "metricasg_test_db":
        raise RuntimeError(
            "Concurrency tests require metricasg_test_db"
        )

    schema_name = f"test_ai_generation_{uuid4().hex}"

    with engine.begin() as connection:
        database_name = connection.execute(
            text("SELECT current_database()")
        ).scalar_one()

        assert database_name == "metricasg_test_db"

        isolation_level = connection.execute(
            text("SHOW transaction_isolation")
        ).scalar_one()

        assert isolation_level == "read committed"

        connection.exec_driver_sql(
            f'CREATE SCHEMA "{schema_name}"'
        )

    isolated_engine = None

    try:
        isolated_engine = create_engine(
            engine.url,
            connect_args={
                "options": (
                    f"-csearch_path={schema_name} "
                    "-c lock_timeout=10000 "
                    "-c statement_timeout=20000"
                ),
            },
        )

        AIRecommendation.metadata.create_all(
            bind=isolated_engine
        )

        yield isolated_engine

    finally:
        if isolated_engine is not None:
            isolated_engine.dispose()

        # Remove only the schema created by this fixture.
        with engine.begin() as connection:
            connection.exec_driver_sql(
                f'DROP SCHEMA IF EXISTS "{schema_name}" CASCADE'
            )


def prepare_concurrent_evaluation(engine):
    with Session(engine) as session:
        data = prepare_evaluation(session)

        evaluation_id = data["evaluation"].id
        user_id = data["user"].id

        context = build_context(
            data["evaluation"]
        )

        session.commit()

        return (
            evaluation_id,
            user_id,
            context.model_dump_json(),
        )


def execute_concurrent_generations(
    engine,
    evaluation_id,
    user_id,
    context_json,
    responses,
):
    barrier = Barrier(2)

    def generate(response_json):
        with Session(engine) as session:
            context = (
                AIRecommendationRequest.model_validate_json(
                    context_json
                )
            )

            response = (
                AIRecommendationResponse.model_validate_json(
                    response_json
                )
            )

            barrier.wait(timeout=10)

            saved = AIRecommendationPersistenceService(
                session
            ).save_recommendations(
                evaluation_id=evaluation_id,
                user_id=user_id,
                context=context,
                response=response,
            )

            return len(saved)

    with ThreadPoolExecutor(max_workers=2) as executor:
        futures = [
            executor.submit(
                generate,
                response.model_dump_json(),
            )
            for response in responses
        ]

        return [
            future.result(timeout=40)
            for future in futures
        ]


def test_concurrent_identical_generations_save_once(
    isolated_generation_engine,
):
    engine = isolated_generation_engine

    evaluation_id, user_id, context_json = (
        prepare_concurrent_evaluation(engine)
    )

    results = execute_concurrent_generations(
        engine,
        evaluation_id,
        user_id,
        context_json,
        [
            build_response(),
            build_response(),
        ],
    )

    assert sorted(results) == [0, 1]

    with Session(engine) as session:
        recommendations = stored_proposals(
            session,
            evaluation_id,
        )

        assert len(recommendations) == 1

        recommendation = recommendations[0]

        assert recommendation.status == (
            AIRecommendationStatus.PENDING
        )

        assert recommendation.improvement_action_id is None

        events = session.execute(
            select(AuditLog).where(
                AuditLog.action
                == "ai_recommendation.generated",
                AuditLog.resource_type
                == "ai_recommendation",
                AuditLog.context["evaluation_id"].as_integer()
                == evaluation_id,
            )
        ).scalars().all()

        assert len(events) == 1
        assert events[0].resource_id == recommendation.id


def test_concurrent_distinct_generations_preserve_both(
    isolated_generation_engine,
):
    engine = isolated_generation_engine

    evaluation_id, user_id, context_json = (
        prepare_concurrent_evaluation(engine)
    )

    first = build_response()
    second = build_response()

    second.recommendations[0].title = (
        "Auditoria de eficiencia"
    )

    second.recommendations[0].description = (
        "Identificar oportunidades de ahorro energetico"
    )

    results = execute_concurrent_generations(
        engine,
        evaluation_id,
        user_id,
        context_json,
        [first, second],
    )

    assert sorted(results) == [1, 1]

    with Session(engine) as session:
        recommendations = stored_proposals(
            session,
            evaluation_id,
        )

        assert len(recommendations) == 2

        assert {
            proposal.title
            for proposal in recommendations
        } == {
            first.recommendations[0].title,
            second.recommendations[0].title,
        }

        events = session.execute(
            select(AuditLog).where(
                AuditLog.action
                == "ai_recommendation.generated",
                AuditLog.context["evaluation_id"].as_integer()
                == evaluation_id,
            )
        ).scalars().all()

        assert len(events) == 2


def test_identical_proposals_are_allowed_in_distinct_evaluations(
    isolated_generation_engine,
):
    engine = isolated_generation_engine

    first_id, first_user, first_context = (
        prepare_concurrent_evaluation(engine)
    )

    # Create a second evaluation using the same owner and
    # methodology, avoiding duplicate fixture identities.
    from app.models.evaluation_model import Evaluation

    with Session(engine) as session:
        original = session.get(Evaluation, first_id)

        assert original is not None

        from sqlalchemy import inspect

        mapper = inspect(Evaluation)

        values = {
            column.key: getattr(original, column.key)
            for column in mapper.column_attrs
            if column.key != "id"
        }

        second_evaluation = Evaluation(**values)

        session.add(second_evaluation)
        session.flush()

        second_id = second_evaluation.id

        second_context = build_context(
            second_evaluation
        ).model_dump_json()

        session.commit()

    assert first_id != second_id

    for evaluation_id, context_json in (
        (first_id, first_context),
        (second_id, second_context),
    ):
        with Session(engine) as session:
            context = (
                AIRecommendationRequest.model_validate_json(
                    context_json
                )
            )

            saved = AIRecommendationPersistenceService(
                session
            ).save_recommendations(
                evaluation_id=evaluation_id,
                user_id=first_user,
                context=context,
                response=build_response(),
            )

            assert len(saved) == 1

    with Session(engine) as session:
        first_proposals = stored_proposals(
            session,
            first_id,
        )

        second_proposals = stored_proposals(
            session,
            second_id,
        )

        assert len(first_proposals) == 1
        assert len(second_proposals) == 1

        assert (
            first_proposals[0].id
            != second_proposals[0].id
        )

        assert (
            first_proposals[0].title
            == second_proposals[0].title
        )
