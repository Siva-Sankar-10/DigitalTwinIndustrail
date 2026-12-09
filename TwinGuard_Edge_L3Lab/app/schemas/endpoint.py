from datetime import datetime
from typing import Literal

from pydantic import BaseModel, ConfigDict, Field


class EndpointEnrollmentRequest(BaseModel):
    hostname: str = Field(min_length=1, max_length=255)
    operating_system: str = Field(min_length=1, max_length=80)
    os_release: str = Field(min_length=1, max_length=120)
    architecture: str = Field(min_length=1, max_length=80)


class EndpointEnrollmentResponse(BaseModel):
    agent_id: str
    token: str
    message: str


class EndpointHost(BaseModel):
    hostname: str = Field(min_length=1, max_length=255)
    operating_system: str = Field(min_length=1, max_length=80)
    os_release: str = Field(min_length=1, max_length=120)
    architecture: str = Field(min_length=1, max_length=80)
    python_version: str = Field(max_length=40)


class EndpointResources(BaseModel):
    cpu_percent: float | None = Field(default=None, ge=0, le=100)
    memory_percent: float | None = Field(default=None, ge=0, le=100)
    memory_total_bytes: int | None = Field(default=None, ge=0)
    memory_available_bytes: int | None = Field(default=None, ge=0)
    disk_percent: float | None = Field(default=None, ge=0, le=100)
    disk_total_bytes: int | None = Field(default=None, ge=0)
    disk_used_bytes: int | None = Field(default=None, ge=0)
    disk_free_bytes: int | None = Field(default=None, ge=0)


class EndpointProcess(BaseModel):
    pid: int = Field(ge=0)
    name: str | None = Field(default=None, max_length=255)
    parent_pid: int | None = Field(default=None, ge=0)
    executable_path: str | None = Field(default=None, max_length=4096)
    executable_sha256: str | None = Field(
        default=None, pattern=r"^[a-fA-F0-9]{64}$"
    )
    hash_status: str = Field(max_length=32)


class EndpointSocketAddress(BaseModel):
    ip: str = Field(min_length=1, max_length=45)
    port: int = Field(ge=0, le=65535)


class EndpointConnection(BaseModel):
    pid: int | None = Field(default=None, ge=0)
    protocol: Literal["tcp", "udp"]
    local_address: EndpointSocketAddress | None = None
    remote_address: EndpointSocketAddress | None = None
    status: str = Field(max_length=40)


class EndpointCollectionSummary(BaseModel):
    process_count: int = Field(ge=0, le=200)
    connection_count: int = Field(ge=0, le=500)
    new_hashes_created: int = Field(ge=0, le=100)
    processes_truncated: bool
    connections_truncated: bool
    errors: list[dict[str, str]] = Field(default_factory=list, max_length=20)


class EndpointNetworkAddress(BaseModel):
    family: str = Field(max_length=40)
    address: str = Field(max_length=100)
    netmask: str | None = Field(default=None, max_length=100)


class EndpointNetworkInterface(BaseModel):
    name: str = Field(min_length=1, max_length=255)
    is_up: bool
    mtu: int | None = Field(default=None, ge=0)
    speed_mbps: int | None = Field(default=None, ge=0)
    is_virtual: bool = False
    virtual_type: str | None = Field(default=None, max_length=60)
    addresses: list[EndpointNetworkAddress] = Field(default_factory=list, max_length=20)


class EndpointListeningPort(BaseModel):
    pid: int | None = Field(default=None, ge=0)
    process_name: str | None = Field(default=None, max_length=255)
    protocol: Literal["tcp", "udp"]
    local_address: EndpointSocketAddress
    state: str = Field(max_length=40)


class EndpointTelemetryRequest(BaseModel):
    model_config = ConfigDict(extra="forbid")

    agent_version: str = Field(min_length=1, max_length=40)
    collected_at: datetime
    host: EndpointHost
    resources: EndpointResources
    processes: list[EndpointProcess] = Field(max_length=200)
    connections: list[EndpointConnection] = Field(max_length=500)
    network_interfaces: list[EndpointNetworkInterface] = Field(default_factory=list, max_length=100)
    listening_ports: list[EndpointListeningPort] = Field(default_factory=list, max_length=1000)
    collection_summary: EndpointCollectionSummary

