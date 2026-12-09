from datetime import datetime, timezone
from uuid import uuid4

from sqlalchemy import DateTime, ForeignKey, Integer, JSON, String
from sqlalchemy.orm import Mapped, mapped_column

from app.db.base import Base


def utc_now():
    return datetime.now(timezone.utc)


class ManagedNetworkDevice(Base):
    """SNMPv3 device profile; secret values stay outside the database."""

    __tablename__ = "managed_network_devices"

    id: Mapped[str] = mapped_column(
        String(36), primary_key=True, default=lambda: str(uuid4())
    )
    name: Mapped[str] = mapped_column(String(120), nullable=False)
    address: Mapped[str] = mapped_column(String(45), nullable=False, unique=True)
    port: Mapped[int] = mapped_column(Integer, nullable=False, default=161)
    security_name: Mapped[str] = mapped_column(String(64), nullable=False)
    auth_protocol: Mapped[str] = mapped_column(String(20), nullable=False)
    auth_secret_env: Mapped[str] = mapped_column(String(120), nullable=False)
    privacy_secret_env: Mapped[str] = mapped_column(String(120), nullable=False)
    last_polled_at: Mapped[datetime | None] = mapped_column(
        DateTime(timezone=True), nullable=True
    )
    last_status: Mapped[str] = mapped_column(
        String(20), nullable=False, default="not_polled"
    )
    last_error: Mapped[str | None] = mapped_column(String(300), nullable=True)
    latest_snapshot: Mapped[dict | None] = mapped_column(JSON, nullable=True)
    created_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), nullable=False, default=utc_now
    )


class ManagedDeviceSimulation(Base):
    __tablename__ = "managed_device_simulations"

    id: Mapped[str] = mapped_column(
        String(36), primary_key=True, default=lambda: str(uuid4())
    )
    device_id: Mapped[str] = mapped_column(
        String(36),
        ForeignKey("managed_network_devices.id", ondelete="CASCADE"),
        nullable=False,
        index=True,
    )
    scenario: Mapped[str] = mapped_column(String(40), nullable=False)
    parameters: Mapped[dict] = mapped_column(JSON, nullable=False, default=dict)
    result: Mapped[dict] = mapped_column(JSON, nullable=False, default=dict)
    created_by: Mapped[str] = mapped_column(String(120), nullable=False)
    created_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), nullable=False, default=utc_now
    )
