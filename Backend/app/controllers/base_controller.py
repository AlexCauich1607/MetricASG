from decimal import Decimal
from fastapi import APIRouter, Depends, Query, HTTPException
from sqlalchemy.orm import Session
from typing import Optional, Type, List, Any, Dict
from pydantic import create_model
from ..services.token_service import get_current_user, require_admin
from app.database.database import get_db
from app.services.base_service import BaseService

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
            import json
            filters_dict = json.loads(filters) if filters else {}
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
