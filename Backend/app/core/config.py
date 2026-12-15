from typing import Literal
from urllib.parse import urlparse
from pydantic import Field, field_validator, model_validator
from pydantic_settings import BaseSettings, SettingsConfigDict
from zoneinfo import ZoneInfo, ZoneInfoNotFoundError

ALLOWED_APP_ENVS = frozenset({"development", "dev", "test", "testing", "staging", "production", "prod"})
ALLOWED_JWT_ALGORITHMS = frozenset({"HS256", "HS384", "HS512"})
_WEAK_SECRET_VALUES = frozenset({
    "secret",
    "changeme",
    "change-me",
    "default",
    "password",
    "jwt_secret",
    "jwt-secret",
    "dev",
    "test",
    "metricasg",
    "supersecret",
})
_WEAK_DB_PASSWORDS = frozenset({
    "",
    "postgres",
    "password",
    "admin",
    "123456",
    "changeme",
    "secret",
    "metricasg",
})
_LOCAL_CORS_HOSTS = frozenset({"localhost", "127.0.0.1", "0.0.0.0", "::1", "[::1]"})

class Settings(BaseSettings):
    app_env: str = Field(
        min_length=1,
        validation_alias="APP_ENV"
    )

    # Conexión principal utilizada por SQLAlchemy.
    database_url: str = Field(
        min_length=1,
        validation_alias="DATABASE_URL",
        repr=False,
    )

    # Directorio privado para almacenar archivos de evidencias.
    evidence_storage_path: str = Field(
        default="/data/evidences",
        min_length=1,
        validation_alias="EVIDENCE_STORAGE_PATH"
    )

    reminder_timezone: str = Field(
        default="America/Merida",
        min_length=1,
        validation_alias="REMINDER_TIMEZONE",
    )

    # SMTP / Email notifications
    smtp_enabled: bool = Field(
        default=False,
        validation_alias="SMTP_ENABLED",
    )

    smtp_host: str = Field(
        default="",
        validation_alias="SMTP_HOST",
    )

    smtp_port: int = Field(
        default=587,
        ge=1,
        le=65535,
        validation_alias="SMTP_PORT",
    )

    smtp_username: str = Field(
        default="",
        validation_alias="SMTP_USERNAME",
    )

    smtp_password: str = Field(
        default="",
        validation_alias="SMTP_PASSWORD",
        repr=False,
    )

    smtp_from_email: str = Field(
        default="",
        validation_alias="SMTP_FROM_EMAIL",
    )

    smtp_use_starttls: bool = Field(
        default=True,
        validation_alias="SMTP_USE_STARTTLS",
    )

    # Configuración JWT.
    jwt_secret_key: str = Field(
        min_length=1,
        validation_alias="JWT_SECRET_KEY",
        repr=False,
    )

    jwt_algorithm: str = Field(
        min_length=1,
        validation_alias="JWT_ALGORITHM"
    )

    # Duración de los tokens.
    access_token_expire_minutes: int = Field(
        gt=0,
        validation_alias="ACCESS_TOKEN_EXPIRE_MINUTES"
    )

    refresh_token_expire_days: int = Field(
        gt=0,
        validation_alias="REFRESH_TOKEN_EXPIRE_DAYS"
    )

    # Cookies de autenticación.
    cookie_secure: bool | None = Field(
        default=None,
        validation_alias="COOKIE_SECURE",
    )

    cookie_samesite: Literal["lax", "strict", "none"] = Field(
        default="lax",
        validation_alias="COOKIE_SAMESITE",
    )

    # Orígenes permitidos para CORS.
    # La conversión a lista se realizará cuando implementemos HU-005.
    cors_origins: str = Field(
        min_length=1,
        validation_alias="CORS_ORIGINS"
    )

    # Configuración opcional del proveedor de IA.
    ai_enabled: bool = Field(
        default=False,
        validation_alias="AI_ENABLED",
    )

    ai_provider: str = Field(
        default="",
        validation_alias="AI_PROVIDER",
    )

    ai_model: str = Field(
        default="",
        validation_alias="AI_MODEL",
    )

    ai_api_key: str = Field(
        default="",
        validation_alias="AI_API_KEY",
        repr=False,
    )

    ai_timeout_seconds: int = Field(
        default=30,
        ge=1,
        le=120,
        validation_alias="AI_TIMEOUT_SECONDS",
    )

    ai_max_input_chars: int = Field(
        default=16000,
        ge=256,
        le=64000,
        validation_alias="AI_MAX_INPUT_CHARS",
    )

    ai_max_output_tokens: int = Field(
        default=2048,
        ge=64,
        le=8192,
        validation_alias="AI_MAX_OUTPUT_TOKENS",
    )

    ai_user_rate_limit_per_hour: int = Field(
        default=30,
        ge=1,
        le=10000,
        validation_alias="AI_USER_RATE_LIMIT_PER_HOUR",
    )

    ai_company_rate_limit_per_hour: int = Field(
        default=100,
        ge=1,
        le=50000,
        validation_alias="AI_COMPANY_RATE_LIMIT_PER_HOUR",
    )

    ai_global_daily_limit: int = Field(
        default=1000,
        ge=1,
        le=500000,
        validation_alias="AI_GLOBAL_DAILY_LIMIT",
    )

    # Configuración de privacidad diferencial para benchmarking (IF12-52).
    benchmark_dp_enabled: bool | None = Field(
        default=None,
        validation_alias="BENCHMARK_DP_ENABLED",
    )

    benchmark_min_group_size: int = Field(
        default=10,
        ge=5,
        le=1000,
        validation_alias="BENCHMARK_MIN_GROUP_SIZE",
    )

    benchmark_dp_epsilon_per_publication: float = Field(
        default=1.0,
        gt=0.0,
        le=10.0,
        validation_alias="BENCHMARK_DP_EPSILON_PER_PUBLICATION",
    )

    benchmark_dp_max_epsilon_budget: float = Field(
        default=5.0,
        gt=0.0,
        le=50.0,
        validation_alias="BENCHMARK_DP_MAX_EPSILON_BUDGET",
    )

    benchmark_dp_global_max_epsilon_budget: float = Field(
        default=20.0,
        gt=0.0,
        le=200.0,
        validation_alias="BENCHMARK_DP_GLOBAL_MAX_EPSILON_BUDGET",
    )

    @property
    def is_production(self) -> bool:
        return self.app_env.strip().lower() in {"production", "prod"}

    @property
    def effective_cookie_secure(self) -> bool:
        if self.cookie_secure is not None:
            return self.cookie_secure
        return self.is_production

    @property
    def effective_benchmark_dp_enabled(self) -> bool:
        if self.benchmark_dp_enabled is not None:
            return self.benchmark_dp_enabled
        return not self.is_production

    @property
    def cors_origins_list(self) -> list[str]:
        return [
            origin.strip().rstrip("/")
            for origin in self.cors_origins.split(",")
            if origin.strip()
        ]

    @field_validator("app_env")
    @classmethod
    def validate_app_env(cls, value: str) -> str:
        normalized = value.strip().lower()
        if normalized not in ALLOWED_APP_ENVS:
            raise ValueError(
                f"Unsupported APP_ENV '{value}'; expected one of {sorted(ALLOWED_APP_ENVS)}"
            )
        return normalized

    @field_validator("jwt_algorithm")
    @classmethod
    def validate_jwt_algorithm(cls, value: str) -> str:
        normalized = value.strip().upper()
        if normalized not in ALLOWED_JWT_ALGORITHMS:
            raise ValueError(
                f"Unsupported JWT_ALGORITHM '{value}'; allowed: {sorted(ALLOWED_JWT_ALGORITHMS)}"
            )
        return normalized

    @field_validator("cors_origins")
    @classmethod
    def validate_cors_origins(cls, value: str) -> str:
        origins = [
            origin.strip()
            for origin in value.split(",")
            if origin.strip()
        ]

        if not origins:
            raise ValueError("CORS_ORIGINS must contain at least one origin")

        if "*" in origins:
            raise ValueError(
                "CORS_ORIGINS must not contain the wildcard origin '*'"
            )

        for origin in origins:
            if "*" in origin:
                raise ValueError(
                    "CORS_ORIGINS must not contain wildcard patterns"
                )
            parsed = urlparse(origin)
            if parsed.scheme not in {"http", "https"} or not parsed.netloc:
                raise ValueError(
                    f"CORS_ORIGINS entry must be a valid HTTP(S) origin: {origin}"
                )

        return value

    @model_validator(mode="after")
    def validate_environment_cors(self):
        origins = self.cors_origins_list

        if self.is_production:
            for origin in origins:
                parsed = urlparse(origin)
                hostname = (parsed.hostname or "").lower()
                if parsed.scheme != "https":
                    raise ValueError(
                        "Production CORS_ORIGINS must use HTTPS explicitly"
                    )
                if (
                    hostname in _LOCAL_CORS_HOSTS
                    or hostname.endswith(".local")
                ):
                    raise ValueError(
                        "Production CORS_ORIGINS must not contain local development origins"
                    )

        return self

    @model_validator(mode="after")
    def validate_security_and_production_settings(self):
        access_minutes = self.access_token_expire_minutes
        refresh_minutes = self.refresh_token_expire_days * 24 * 60
        if access_minutes >= refresh_minutes:
            raise ValueError(
                "ACCESS_TOKEN_EXPIRE_MINUTES must be strictly less than REFRESH_TOKEN_EXPIRE_DAYS"
            )

        if self.cookie_samesite == "none" and not self.effective_cookie_secure:
            raise ValueError(
                "COOKIE_SAMESITE='none' requires COOKIE_SECURE=true"
            )

        if self.is_production:
            secret = self.jwt_secret_key.strip()
            if len(secret) < 32 or secret.lower() in _WEAK_SECRET_VALUES:
                raise ValueError(
                    "Production JWT_SECRET_KEY must be at least 32 characters and non-default"
                )

            if self.access_token_expire_minutes > 60:
                raise ValueError(
                    "Production ACCESS_TOKEN_EXPIRE_MINUTES must not exceed 60 minutes"
                )

            if self.refresh_token_expire_days > 90:
                raise ValueError(
                    "Production REFRESH_TOKEN_EXPIRE_DAYS must not exceed 90 days"
                )

            if self.cookie_secure is False:
                raise ValueError(
                    "Production COOKIE_SECURE must be true"
                )

            parsed_db = urlparse(self.database_url)
            if not parsed_db.scheme.startswith("postgresql"):
                raise ValueError(
                    "Production DATABASE_URL must use PostgreSQL"
                )
            db_password = (parsed_db.password or "").strip()
            if db_password.lower() in _WEAK_DB_PASSWORDS:
                raise ValueError(
                    "Production DATABASE_URL must not use empty or default credentials"
                )

        return self

    @model_validator(mode="after")
    def validate_ai_configuration(self):
        if not self.ai_enabled:
            return self

        if self.ai_provider.strip().lower() != "gemini":
            raise ValueError(
                "AI_PROVIDER must be 'gemini' when AI_ENABLED=true"
            )

        if not self.ai_model.strip():
            raise ValueError(
                "AI_MODEL is required when AI_ENABLED=true"
            )

        if not self.ai_api_key.strip():
            raise ValueError(
                "AI_API_KEY is required when AI_ENABLED=true"
            )

        return self

    model_config = SettingsConfigDict(
        case_sensitive=False,
        extra="ignore",
        hide_input_in_errors=True,
    )

    @model_validator(mode="after")
    def validate_smtp_configuration(self):
        if not self.smtp_enabled:
            return self

        if not self.smtp_host.strip():
            raise ValueError(
                "SMTP_HOST is required when SMTP_ENABLED=true"
            )

        if not self.smtp_from_email.strip():
            raise ValueError(
                "SMTP_FROM_EMAIL is required when SMTP_ENABLED=true"
            )

        if bool(self.smtp_username) != bool(self.smtp_password):
            raise ValueError(
                "SMTP_USERNAME and SMTP_PASSWORD must be configured together"
            )

        return self

    @field_validator("reminder_timezone")
    @classmethod
    def validate_reminder_timezone(cls, value: str) -> str:
        try:
            ZoneInfo(value)
        except (ZoneInfoNotFoundError, ValueError) as exc:
            raise ValueError(
                f"Invalid reminder timezone: {value}"
            ) from exc

        return value

settings = Settings()
