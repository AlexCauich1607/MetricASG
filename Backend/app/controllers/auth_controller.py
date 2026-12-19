from ..services.token_service import get_current_user, require_admin
from fastapi import APIRouter, Depends, HTTPException, Response, Request
from sqlalchemy.orm import Session
from pydantic import BaseModel, Field

from app.core.config import settings
from app.core.csrf import (
    apply_no_store_headers,
    clear_csrf_cookie,
    generate_csrf_token,
    set_csrf_cookie,
    validate_cookie_csrf,
)
from app.core.password_policy import PASSWORD_MAX_LENGTH, PASSWORD_MIN_LENGTH

from app.database.database import get_db
from app.services.auth_service import AuthService
from ..models.user_model import User
from ..models.user_response_model import UserResponse


auth_service = AuthService()

class RefreshRequest(BaseModel):
    refresh_token: str
    

class LoginRequest(BaseModel):
    email: str
    password: str

class ChangePasswordRequest(BaseModel):
    new_password: str = Field(
        min_length=PASSWORD_MIN_LENGTH,
        max_length=PASSWORD_MAX_LENGTH,
    )
    bf_password: str

class RegisterRequest(BaseModel):
    name: str
    lastname: str
    position: str

    email: str
    phone: str
    password: str = Field(
        min_length=PASSWORD_MIN_LENGTH,
        max_length=PASSWORD_MAX_LENGTH,
    )


class AdminRequest(BaseModel):
    name: str
    lastname: str
    email: str
    password: str = Field(
        min_length=PASSWORD_MIN_LENGTH,
        max_length=PASSWORD_MAX_LENGTH,
    )



class AuthController:
    prefix = "auth"

    def __init__(self):
        self.router = APIRouter(
            prefix=f"/api/{self.prefix}",
            tags=["Auth"]
        )
        
        @self.router.post("/login")
        def login(payload: LoginRequest,response: Response, db: Session = Depends(get_db)):
            result =  auth_service.login(
                payload.email,
                payload.password,
                db
            )
            
            response.set_cookie(
                key="refresh_token",
                value=result["refresh_token"],
                httponly=True,
                secure=settings.effective_cookie_secure,
                samesite=settings.cookie_samesite,
                max_age=settings.refresh_token_expire_days * 24 * 60 * 60
            )
            set_csrf_cookie(response, generate_csrf_token())
            apply_no_store_headers(response)

            result.pop("refresh_token")

            return result

  
        @self.router.post("/register", response_model=UserResponse)
        def register(payload: RegisterRequest, db: Session = Depends(get_db)):
            if not settings.public_registration_enabled:
                raise HTTPException(
                    status_code=403,
                    detail="Public registration is disabled in this environment.",
                )
            return auth_service.create_user(payload.model_dump(), db)
     
        @self.router.post("/create-admin", response_model=UserResponse, dependencies=[Depends(require_admin)])
        def create_admin(payload: AdminRequest, db: Session = Depends(get_db), current_user: User = Depends(get_current_user)):
            return auth_service.create_admin(
                payload.model_dump(),
                db,
                actor_id=current_user.id,
            )
        
        @self.router.post("/refresh-token")
        def refresh_token(
            request: Request,
            response: Response,
            db: Session = Depends(get_db)
        ):
            validate_cookie_csrf(request)
            result = auth_service.refresh(request, db)

            response.set_cookie(
                key="refresh_token",
                value=result["refresh_token"],
                httponly=True,
                secure=settings.effective_cookie_secure,
                samesite=settings.cookie_samesite,
                max_age=settings.refresh_token_expire_days * 24 * 60 * 60
            )
            set_csrf_cookie(response, generate_csrf_token())
            apply_no_store_headers(response)

            result.pop("refresh_token")

            return result
        
        @self.router.post("/change-password")
        def change_password(
            payload: ChangePasswordRequest,
            response: Response,
            current_user = Depends(get_current_user),
            db: Session = Depends(get_db)
        ):
            apply_no_store_headers(response)
            return auth_service.chage_password(
                current_user.id,
                payload.new_password,
                payload.bf_password,
                db
            )
            
        @self.router.post("/logout")
        def logout(
            request: Request,
            response: Response,
            db: Session = Depends(get_db)
        ):
            validate_cookie_csrf(request)
            result = auth_service.logout(request, db)

            response.delete_cookie(
                key="refresh_token",
                httponly=True,
                secure=settings.effective_cookie_secure,
                samesite=settings.cookie_samesite,
            )
            clear_csrf_cookie(response)
            apply_no_store_headers(response)

            return result
