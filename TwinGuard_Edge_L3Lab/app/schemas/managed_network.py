import re

from pydantic import BaseModel, ConfigDict, Field, field_validator, model_validator


_SECRET_ENV_NAME = re.compile(r"^TWINGUARD_SNMP_SECRET_[A-Z0-9_]{1,90}$")


class ManagedNetworkDeviceCreate(BaseModel):
    model_config = ConfigDict(extra="forbid")

    name: str = Field(min_length=1, max_length=120)
    address: str = Field(min_length=2, max_length=45)
    port: int = Field(default=161, ge=1, le=65535)
    security_name: str = Field(min_length=1, max_length=64)
    auth_protocol: str = Field(default="SHA256", pattern="^(SHA256|SHA384|SHA512)$")
    auth_secret_env: str = Field(min_length=25, max_length=120)
    privacy_secret_env: str = Field(min_length=25, max_length=120)

    @field_validator("address")
    @classmethod
    def validate_address(cls, value: str) -> str:
        import ipaddress

        try:
            return ipaddress.ip_address(value.strip()).compressed
        except ValueError as exc:
            raise ValueError("Enter a literal IPv4 or IPv6 address") from exc

    @field_validator("auth_secret_env", "privacy_secret_env")
    @classmethod
    def validate_secret_reference(cls, value: str) -> str:
        if not _SECRET_ENV_NAME.fullmatch(value):
            raise ValueError(
                "Secret references must use the TWINGUARD_SNMP_SECRET_ prefix"
            )
        return value

    @model_validator(mode="after")
    def ensure_separate_secrets(self):
        if self.auth_secret_env == self.privacy_secret_env:
            raise ValueError("Authentication and privacy secrets need separate references")
        return self


class ManagedNetworkDiscoveryRequest(BaseModel):
    """Explicit, bounded SNMPv3 discovery request for one allowlisted subnet."""

    model_config = ConfigDict(extra="forbid")

    cidr: str = Field(min_length=3, max_length=43)
    security_name: str = Field(min_length=1, max_length=64)
    port: int = Field(default=161, ge=1, le=65535)
    auth_protocol: str = Field(default="SHA256", pattern="^(SHA256|SHA384|SHA512)$")
    auth_secret_env: str = Field(min_length=25, max_length=120)
    privacy_secret_env: str = Field(min_length=25, max_length=120)

    @field_validator("cidr")
    @classmethod
    def validate_cidr(cls, value: str) -> str:
        import ipaddress

        try:
            network = ipaddress.ip_network(value.strip(), strict=False)
        except ValueError as exc:
            raise ValueError("Enter a valid IPv4 or IPv6 CIDR") from exc
        if not network.is_private:
            raise ValueError("Only a private lab subnet can be discovered")
        if network.num_addresses > 256:
            raise ValueError("Subnet discovery is capped at 256 addresses per request")
        return network.with_prefixlen

    @field_validator("auth_secret_env", "privacy_secret_env")
    @classmethod
    def validate_secret_reference(cls, value: str) -> str:
        if not _SECRET_ENV_NAME.fullmatch(value):
            raise ValueError(
                "Secret references must use the TWINGUARD_SNMP_SECRET_ prefix"
            )
        return value

    @model_validator(mode="after")
    def ensure_separate_secrets(self):
        if self.auth_secret_env == self.privacy_secret_env:
            raise ValueError("Authentication and privacy secrets need separate references")
        return self
