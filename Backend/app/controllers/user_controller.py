from decimal import Decimal
from fastapi import APIRouter, Depends, Query, HTTPException
from sqlalchemy.orm import Session
from typing import Optional, Type, List, Any, Dict
from pydantic import create_model
from ..services.token_service import get_current_user, require_admin
from ..database.database import get_db
from ..services.base_service import BaseService
from .base_controller import generate_schema, parse_filters_query
from ..models.user_model import User
from ..utils.orm import orm_to_dict
from ..models.user_response_model import UserResponse
from ..services.user_service import UserService

class UsersController:
    model: Type = User 
    prefix: str = "users"
    

    def __init__(self):
        self.Schema = generate_schema(self.model)
        self.router = APIRouter(prefix=f"/api/{self.prefix}", tags=[self.prefix.capitalize()], dependencies=[Depends(get_current_user)])

        @self.router.get("/", response_model=List[UserResponse],dependencies=[Depends(require_admin)])
        def read_all(
            db: Session = Depends(get_db),
            order_by: Optional[str] = Query(None),
            order_dir: str = Query("asc"),
            filters: Optional[str] = Query(None),
            limit: int = Query(100, ge=1, le=100),
            offset: int = Query(0, ge=0),
        ):
            filters_dict = parse_filters_query(filters, self.model)
            return BaseService(self.model, db).read_all(
                filters=filters_dict,
                order_by=order_by,
                order_dir=order_dir,
                limit=limit,
                offset=offset,
            )

        @self.router.get(
            "/{item_id}",
            response_model=UserResponse,
            dependencies=[Depends(require_admin)]
        )
        def read(item_id: int, db: Session = Depends(get_db)):
            obj = BaseService(self.model, db).read(item_id)

            if not obj:
                raise HTTPException(404, "Item not found")

            data = orm_to_dict(obj)
            data.pop("password", None)

            return data

        @self.router.post(
            "/",
            response_model=UserResponse,
            dependencies=[Depends(require_admin)],
        )
        def create(
            data: Dict[str, Any],
            db: Session = Depends(get_db),
            current_user: User = Depends(get_current_user),
        ):
            return UserService(self.model, db).create(
                data,
                actor_id=current_user.id,
            )

        @self.router.put(
            "/{item_id}",
            response_model=UserResponse,
            dependencies=[Depends(require_admin)],
        )

        def update(
            item_id: int,
            data: Dict[str, Any],
            db: Session = Depends(get_db),
            current_user: User = Depends(get_current_user),
        ):
            data.pop("role", None)
            data.pop("active", None)
            data.pop("password", None)

            updated = UserService(self.model, db).update(
                item_id,
                data,
                actor_id=current_user.id,
            )

            if not updated:
                raise HTTPException(404, "Item not found")

            return updated

        @self.router.get("/profile/me", response_model=UserResponse)
        def read_current_user(
            current_user: User = Depends(get_current_user)
        ):
            data = orm_to_dict(current_user)
            data.pop("password", None)

            return data

        @self.router.put("/profile/me", response_model=UserResponse)
        def update_current_user(
            data: Dict[str, Any],
            current_user: User = Depends(get_current_user),
            db: Session = Depends(get_db)
        ):
            data.pop("id", None)
            data.pop("role", None)
            data.pop("active", None)
            data.pop("password", None)

            updated = UserService(self.model, db).update_profile(
                current_user.id,
                data,
            )

            if not updated:
                raise HTTPException(404, "Item not found")

            result = orm_to_dict(updated)
            result.pop("password", None)

            return result
