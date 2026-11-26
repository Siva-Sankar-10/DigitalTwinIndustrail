
import uuid
from datetime import datetime, timezone

from sqlalchemy import (
    Boolean,
    CheckConstraint,
    DateTime,
    ForeignKey,
    Index,
    Integer,
    String,
    Text,
)
from sqlalchemy.orm import Mapped, mapped_column, relationship

from app.db.base import Base


def utc_now():
    return datetime.now(timezone.utc)


class Device(Base):
    __tablename__ = "devices"

    __table_args__ = (
        Index("ix_devices_network_status", "network_id", "status"),
        Index("ix_devices_hostname", "hostname"),
        Index("ix_devices_identity_state", "identity_state"),
    )

    id: Mapped[str] = mapped_column(
        String(36),
        primary_key=True,
        default=lambda: str(uuid.uuid4()),
    )

    network_id: Mapped[str | None] = mapped_column(
        ForeignKey("networks.id", ondelete="SET NULL"),
        nullable=True,
        index=True,
    )

    hostname: Mapped[str | None] = mapped_column(
        String(255),
        nullable=True,
    )

    vendor: Mapped[str | None] = mapped_column(
        String(120),
        nullable=True,
    )

    device_type: Mapped[str] = mapped_column(
        String(60),
        default="unknown",
        nullable=False,
    )

    identity_state: Mapped[str] = mapped_column(
        String(30),
        default="new",
        server_default="new",
        nullable=False,
    )

    status: Mapped[str] = mapped_column(
        String(30),
        default="unknown",
        server_default="unknown",
        nullable=False,
    )

    trust_state: Mapped[str] = mapped_column(
        String(30),
        default="untrusted",
        nullable=False,
    )

    first_seen_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True),
        default=utc_now,
        nullable=False,
    )

    last_seen_at: Mapped[datetime | None] = mapped_column(
        DateTime(timezone=True),
        nullable=True,
    )

    last_positive_seen_at: Mapped[datetime | None] = mapped_column(
        DateTime(timezone=True),
        nullable=True,
    )

    created_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True),
        default=utc_now,
        nullable=False,
    )

    updated_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True),
        default=utc_now,
        onupdate=utc_now,
        nullable=False,
    )

    network: Mapped["Network | None"] = relationship(
        back_populates="devices",
    )

    interfaces: Mapped[list["DeviceInterface"]] = relationship(
        back_populates="device",
        cascade="all, delete-orphan",
    )

    observations: Mapped[list["DeviceObservation"]] = relationship(
        back_populates="device",
        cascade="all, delete-orphan",
    )


class DeviceInterface(Base):
    __tablename__ = "device_interfaces"

    __table_args__ = (
        Index("ix_device_interfaces_mac", "mac_address"),
        Index("ix_device_interfaces_ip", "ip_address"),
    )

    id: Mapped[str] = mapped_column(
        String(36),
        primary_key=True,
        default=lambda: str(uuid.uuid4()),
    )

    device_id: Mapped[str] = mapped_column(
        ForeignKey("devices.id", ondelete="CASCADE"),
        nullable=False,
        index=True,
    )

    ip_address: Mapped[str | None] = mapped_column(
        String(45),
        nullable=True,
    )

    mac_address: Mapped[str | None] = mapped_column(
        String(32),
        nullable=True,
    )

    interface_name: Mapped[str | None] = mapped_column(
        String(100),
        nullable=True,
    )

    is_primary: Mapped[bool] = mapped_column(
        Boolean,
        default=False,
        nullable=False,
    )

    created_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True),
        default=utc_now,
        nullable=False,
    )

    device: Mapped["Device"] = relationship(
        back_populates="interfaces",
    )


class DeviceObservation(Base):
    __tablename__ = "device_observations"

    __table_args__ = (
        Index(
            "ix_device_observations_device_time",
            "device_id",
            "observed_at",
        ),
        CheckConstraint(
            "confidence >= 0 AND confidence <= 100",
            name="ck_observation_confidence_range",
        ),
    )

    id: Mapped[str] = mapped_column(
        String(36),
        primary_key=True,
        default=lambda: str(uuid.uuid4()),
    )

    device_id: Mapped[str] = mapped_column(
        ForeignKey("devices.id", ondelete="CASCADE"),
        nullable=False,
        index=True,
    )

    source: Mapped[str] = mapped_column(
        String(60),
        nullable=False,
    )

    confidence: Mapped[int] = mapped_column(
        Integer,
        default=0,
        nullable=False,
    )

    details: Mapped[str | None] = mapped_column(
        Text,
        nullable=True,
    )

    observed_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True),
        default=utc_now,
        nullable=False,
    )

    device: Mapped["Device"] = relationship(
        back_populates="observations",
    )
