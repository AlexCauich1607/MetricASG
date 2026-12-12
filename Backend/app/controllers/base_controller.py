from datetime import date, datetime
from decimal import Decimal
import json
import math
from fastapi import APIRouter, Depends, Query, HTTPException
from sqlalchemy import BigInteger, Enum as SqlEnum
from sqlalchemy.orm import Session
from typing import Optional, Type, List, Any, Dict
from pydantic import create_model
from ..services.token_service import get_current_user, require_admin
from app.database.database import get_db
from app.services.base_service import BaseService

_PG_INT32_MIN = -2147483648
_PG_INT32_MAX = 2147483647


def _reject_json_constant(constant: str) -> None:
    raise ValueError(f"Unsupported JSON constant: {constant}")


def _validate_scalar_filter_value(
    field: str,
    value: Any,
    python_type: Any,
    column: Any = None,
) -> None:
    if column is not None and isinstance(column.type, SqlEnum):
        allowed_values = set(column.type.enums or ())
        if not isinstance(value, str) or (allowed_values and value not in allowed_values):
            raise HTTPException(
                status_code=422,
                detail=f"Invalid enum filter value for '{field}'",
            )
        return

    if python_type is bool:
        if not isinstance(value, bool):
            raise HTTPException(
                status_code=422,
                detail=f"Invalid boolean filter value for '{field}'",
            )
    elif python_type is int:
        if isinstance(value, bool) or not isinstance(value, int):
            raise HTTPException(
                status_code=422,
                detail=f"Invalid integer filter value for '{field}'",
            )
        if column is None or not isinstance(column.type, BigInteger):
            if not (_PG_INT32_MIN <= value <= _PG_INT32_MAX):
                raise HTTPException(
                    status_code=422,
                    detail=f"Integer filter value out of range for '{field}'",
                )
    elif python_type in (float, Decimal):
        if isinstance(value, bool) or not isinstance(value, (int, float)):
            raise HTTPException(
                status_code=422,
                detail=f"Invalid numeric filter value for '{field}'",
            )
        if isinstance(value, float) and not math.isfinite(value):
            raise HTTPException(
                status_code=422,
                detail=f"Invalid numeric filter value for '{field}'",
            )
    elif python_type is datetime:
        if not isinstance(value, str):
            raise HTTPException(
                status_code=422,
                detail=f"Invalid datetime filter value for '{field}'",
            )
        try:
            datetime.fromisoformat(value.replace("Z", "+00:00"))
        except ValueError as exc:
            raise HTTPException(
                status_code=422,
                detail=f"Invalid datetime filter value for '{field}'",
            ) from exc
    elif python_type is date:
        if not isinstance(value, str):
            raise HTTPException(
                status_code=422,
                detail=f"Invalid date filter value for '{field}'",
            )
        try:
            date.fromisoformat(value)
        except ValueError as exc:
            raise HTTPException(
                status_code=422,
                detail=f"Invalid date filter value for '{field}'",
            ) from exc
    elif python_type is str:
        if not isinstance(value, str):
            raise HTTPException(
                status_code=422,
                detail=f"Invalid string filter value for '{field}'",
            )
    elif isinstance(value, (dict, list)):
        raise HTTPException(
            status_code=422,
            detail=f"Invalid filter value for '{field}'",
        )


def parse_filters_query(
    filters: Optional[str],
    model: Optional[Type] = None,
) -> Dict[str, Any]:
    """Parse and validate the JSON `filters` query parameter."""
    if filters is None or filters == "":
        return {}

    try:
        parsed = json.loads(filters, parse_constant=_reject_json_constant)
    except (json.JSONDecodeError, TypeError, ValueError) as exc:
        raise HTTPException(
            status_code=422,
            detail="Invalid filters JSON",
        ) from exc

    if not isinstance(parsed, dict):
        raise HTTPException(
            status_code=422,
            detail="Filters must be a JSON object",
        )

    if model is None:
        return parsed

    table_columns = model.__table__.columns
    for field, value in parsed.items():
        if value is None or field not in table_columns:
            continue

        column = table_columns[field]
        try:
            python_type = column.type.python_type
        except NotImplementedError:
            python_type = None

        if isinstance(value, dict):
            raise HTTPException(
                status_code=422,
                detail=f"Invalid filter value for '{field}'",
            )

        if isinstance(value, list):
            for item in value:
                if item is None or isinstance(item, (dict, list)):
                    raise HTTPException(
                        status_code=422,
                        detail=f"Invalid filter value for '{field}'",
                    )
                _validate_scalar_filter_value(field, item, python_type, column)
        else:
            _validate_scalar_filter_value(field, value, python_type, column)

    return parsed

def generate_schema(model: Type):
    fields = {}

    for column in model.__table__.columns:
        python_type = getattr(column.type, "python_type", Any)

        if python_type is Decimal:
            python_type = float

        if column.nullable or column.default is not None:
            python_type = Optional[python_type]
            default = None
        else:
            default = ...

        fields[column.name] = (python_type, default)

    return create_model(f"{model.__name__}Schema", **fields)

class BaseController:
    model: Type = None
    prefix: str = None
    service_class = BaseService
    create_schema = None
    update_schema = None

    read_only_admin: bool =  False
    read_all_only_admin: bool = False
    create_only_admin: bool = False
    update_only_admin: bool = False
    delete_only_admin: bool = False
    

    def __init__(self):
        if not self.model or not self.prefix:
            raise Exception("Debes definir 'model' y 'prefix' en la clase hija.")

        self.Schema = generate_schema(self.model)
        CreateSchema = self.create_schema or Dict[str, Any]
        UpdateSchema = self.update_schema or Dict[str, Any]

        def payload_dict(data):
            if isinstance(data, dict):
                return data

            if hasattr(data, "model_dump"):
                return data.model_dump(exclude_unset=True)

            return data.dict(exclude_unset=True)
        read_all_dependencies = (
            [Depends(require_admin)]
            if self.read_all_only_admin
            else []
        )

        read_dependencies = (
            [Depends(require_admin)]
            if self.read_only_admin
            else []
        )

        create_dependencies = (
            [Depends(require_admin)]
            if self.create_only_admin
            else []
        )

        update_dependencies = (
            [Depends(require_admin)]
            if self.update_only_admin
            else []
        )

        delete_dependencies = (
            [Depends(require_admin)]
            if self.delete_only_admin
            else []
        )
        self.router = APIRouter(prefix=f"/api/{self.prefix}", tags=[self.prefix.capitalize()], dependencies=[Depends(get_current_user)])
        @self.router.get("/", response_model=List[self.Schema],  dependencies=read_all_dependencies)
        def read_all(
            db: Session = Depends(get_db),
            order_by: Optional[str] = Query(None),
            order_dir: str = Query("asc"),
            filters: Optional[str] = Query(None)
        ):
            filters_dict = parse_filters_query(filters, self.model)
            return self.service_class(self.model, db).read_all(
                filters=filters_dict,
                order_by=order_by,
                order_dir=order_dir
            )

        @self.router.get("/{item_id}", response_model=self.Schema, dependencies=read_dependencies)
        def read(item_id: int, db: Session = Depends(get_db)):
            obj = self.service_class(self.model, db).read(item_id)
            if not obj:
                raise HTTPException(404, "Item not found")
            return obj

        @self.router.post(
            "/",
            response_model=self.Schema,
            dependencies=create_dependencies,
        )
        def create(
            data: CreateSchema,
            db: Session = Depends(get_db),
            current_user = Depends(get_current_user),
        ):
            data = payload_dict(data)
            service = self.service_class(self.model, db)

            if getattr(service, "requires_actor", False):
                return service.create(
                    data,
                    actor_id=current_user.id,
                )

            return service.create(data)

        @self.router.put(
            "/{item_id}",
            response_model=self.Schema,
            dependencies=update_dependencies,
        )
        def update(
            item_id: int,
            data: UpdateSchema,
            db: Session = Depends(get_db),
            current_user = Depends(get_current_user),
        ):
            data = payload_dict(data)
            service = self.service_class(self.model, db)

            if getattr(service, "requires_actor", False):
                updated = service.update(
                    item_id,
                    data,
                    actor_id=current_user.id,
                )
            else:
                updated = service.update(item_id, data)

            if not updated:
                raise HTTPException(404, "Item not found")

            return updated

        @self.router.delete(
            "/{item_id}",
            dependencies=delete_dependencies,
        )
        def delete(
            item_id: int,
            db: Session = Depends(get_db),
            current_user = Depends(get_current_user),
        ):
            service = self.service_class(self.model, db)

            if getattr(service, "requires_actor", False):
                deleted = service.delete(
                    item_id,
                    actor_id=current_user.id,
                )
            else:
                deleted = service.delete(item_id)

            if not deleted:
                raise HTTPException(404, "Item not found")

            return {"success": True}
