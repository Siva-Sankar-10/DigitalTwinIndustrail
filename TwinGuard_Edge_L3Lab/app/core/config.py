from functools import lru_cache
from pathlib import Path

from pydantic import Field
from pydantic_settings import BaseSettings, SettingsConfigDict


PROJECT_ROOT = Path(__file__).resolve().parents[2]


class Settings(BaseSettings):

    model_config = SettingsConfigDict(
        env_file=PROJECT_ROOT / ".env",
        env_file_encoding="utf-8",
        case_sensitive=False,
        extra="ignore",
    )

    app_name: str = "TwinGuard Edge"
    app_version: str = "0.4.0"
    app_env: str = "development"

    host: str = "127.0.0.1"
    port: int = 8000

    database_url: str = "sqlite:///./data/twinguard.db"

    monitoring_mode: str = "hybrid"
    tailscale_enabled: bool = False
    tailscale_trust_identity_headers: bool = Field(default=False, validation_alias="TAILSCALE_TRUST_IDENTITY_HEADERS")
    tailscale_admin_users: str = Field(default="", validation_alias="TAILSCALE_ADMIN_USERS")

    log_level: str = "INFO"

    enrollment_key: str | None = Field(default=None, validation_alias="TWINGUARD_ENROLLMENT_KEY")
    admin_api_key: str | None = Field(default=None, validation_alias="TWINGUARD_ADMIN_API_KEY")
    auth_secret_key: str | None = Field(default=None, validation_alias="TWINGUARD_AUTH_SECRET_KEY")
    management_cidrs: str = Field(default="", validation_alias="TWINGUARD_MANAGEMENT_CIDRS")
    allow_loopback_snmp_mock: bool = Field(
        default=False, validation_alias="TWINGUARD_ALLOW_LOOPBACK_SNMP_MOCK"
    )
    automatic_discovery_enabled: bool = Field(
        default=False, validation_alias="TWINGUARD_AUTOMATIC_DISCOVERY_ENABLED"
    )


@lru_cache
def get_settings() -> Settings:
    return Settings()


settings = get_settings()
