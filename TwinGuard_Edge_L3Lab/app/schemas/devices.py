
import ipaddress

from datetime import datetime
from pydantic import BaseModel, ConfigDict, Field, field_validator


class NetworkCreate(BaseModel):
    name: str = Field(min_length=1, max_length=120)
    cidr: str | None = Field(default=None, max_length=64)
    gateway_ip: str | None = Field(default=None, max_length=45)
    description: str | None = Field(default=None, max_length=500)

    @field_validator("cidr")
    @classmethod
    def validate_cidr(cls, value):
        if value is not None:
            try:
                ipaddress.ip_network(value, strict=False)
            except ValueError as exc:
                raise ValueError("Invalid network CIDR") from exc
        return value

    @field_validator("gateway_ip")
    @classmethod
    def validate_gateway(cls, value):
        if value is not None:
            try:
                ipaddress.ip_address(value)
            except ValueError as exc:
                raise ValueError("Invalid gateway IP address") from exc
        return value


class NetworkUpdate(BaseModel):
    name: str | None = Field(default=None, min_length=1, max_length=120)
    cidr: str | None = Field(default=None, max_length=64)
    gateway_ip: str | None = Field(default=None, max_length=45)
    description: str | None = Field(default=None, max_length=500)

    @field_validator("cidr")
    @classmethod
    def validate_update_cidr(cls, value):
        if value is not None:
            try:
                ipaddress.ip_network(value, strict=False)
            except ValueError as exc:
                raise ValueError("Invalid network CIDR") from exc
        return value

    @field_validator("gateway_ip")
    @classmethod
    def validate_update_gateway(cls, value):
        if value is not None:
            try:
                ipaddress.ip_address(value)
            except ValueError as exc:
                raise ValueError("Invalid gateway IP address") from exc
        return value


class ManualDeviceCreate(BaseModel):
    network_id: str = Field(min_length=36, max_length=36)
    ip_address: str = Field(min_length=3, max_length=45)
    hostname: str | None = Field(default=None, max_length=255)
    device_type: str = Field(default="unknown", min_length=1, max_length=60)

    @field_validator("ip_address")
    @classmethod
    def validate_private_ip(cls, value):
        try:
            address = ipaddress.ip_address(value)
        except ValueError as exc:
            raise ValueError("Enter a valid literal IP address") from exc
        if not address.is_private or address.is_multicast or address.is_unspecified:
            raise ValueError("Manual ICMP checks are limited to private unicast addresses")
        return str(address)


class DeviceTrustUpdate(BaseModel):
    trusted: bool


class NetworkRead(BaseModel):
    model_config = ConfigDict(from_attributes=True)

    id: str
    name: str
    cidr: str | None
    gateway_ip: str | None
    description: str | None
    identity_key: str | None = None
    last_scan_at: datetime | None = None
    last_scan_interface: str | None = None
    last_scan_device_count: int | None = None
    last_scan_targets: int | None = None
    last_scan_status: str | None = None
    connected_now: bool = False
    created_at: datetime
    updated_at: datetime


class DeviceObservationCreate(BaseModel):
    network_id: str = Field(min_length=1, max_length=36)
    source: str = Field(min_length=1, max_length=60)
    confidence: int = Field(ge=0, le=100)
    mac_address: str | None = Field(default=None, max_length=32)
    ip_address: str | None = Field(default=None, max_length=45)
    hostname: str | None = Field(default=None, max_length=255)
    vendor: str | None = Field(default=None, max_length=120)
    device_type: str = Field(default="unknown", min_length=1, max_length=60)
    details: str | None = Field(default=None, max_length=4000)
    observed_at: datetime | None = None


class DeviceInterfaceRead(BaseModel):
    model_config = ConfigDict(from_attributes=True)

    id: str
    ip_address: str | None
    mac_address: str | None
    interface_name: str | None
    is_primary: bool
    created_at: datetime


class DeviceRead(BaseModel):
    model_config = ConfigDict(from_attributes=True)

    id: str
    network_id: str | None
    hostname: str | None
    vendor: str | None
    device_type: str
    identity_state: str
    status: str
    trust_state: str
    first_seen_at: datetime
    last_seen_at: datetime | None
    last_positive_seen_at: datetime | None
    created_at: datetime
    updated_at: datetime
    interfaces: list[DeviceInterfaceRead]


class DeviceObservationRead(BaseModel):
    model_config = ConfigDict(from_attributes=True)

    id: str
    device_id: str
    source: str
    confidence: int
    details: str | None
    observed_at: datetime


class DeviceRegistrationResponse(BaseModel):
    decision: str
    created: bool
    message: str
    device: DeviceRead
