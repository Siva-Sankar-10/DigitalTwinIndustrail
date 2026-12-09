import uuid
from datetime import datetime, timezone

from sqlalchemy import (
    Boolean,
    DateTime,
    ForeignKey,
    Integer,
    String,
    UniqueConstraint,
)
from sqlalchemy.orm import Mapped, mapped_column, relationship

from app.db.base import Base


def utc_now():
    return datetime.now(timezone.utc)


class Network(Base):
    __tablename__ = "networks"

    id: Mapped[str] = mapped_column(
        String(36),
        primary_key=True,
        default=lambda: str(uuid.uuid4()),
    )

    name: Mapped[str] = mapped_column(
        String(120),
        nullable=False,
    )

    cidr: Mapped[str | None] = mapped_column(
        String(64),
        nullable=True,
    )

    gateway_ip: Mapped[str | None] = mapped_column(
        String(45),
        nullable=True,
    )

    description: Mapped[str | None] = mapped_column(
        String(500),
        nullable=True,
    )

    # Stable identity separates Wi-Fi/LANs that happen to reuse the same CIDR.
    identity_key: Mapped[str | None] = mapped_column(
        String(300), nullable=True, unique=True, index=True
    )

    last_scan_at: Mapped[datetime | None] = mapped_column(
        DateTime(timezone=True), nullable=True
    )

    last_scan_interface: Mapped[str | None] = mapped_column(
        String(100), nullable=True
    )

    last_scan_device_count: Mapped[int | None] = mapped_column(
        Integer, nullable=True
    )

    last_scan_targets: Mapped[int | None] = mapped_column(
        Integer, nullable=True
    )

    last_scan_status: Mapped[str | None] = mapped_column(
        String(30), nullable=True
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

    interfaces: Mapped[list["NetworkInterface"]] = relationship(
        back_populates="network",
        cascade="all, delete-orphan",
    )

    devices: Mapped[list["Device"]] = relationship(
        back_populates="network",
    )


class NetworkInterface(Base):
    __tablename__ = "network_interfaces"

    __table_args__ = (
        UniqueConstraint(
            "network_id",
            "name",
            name="uq_network_interface_name",
        ),
    )

    id: Mapped[str] = mapped_column(
        String(36),
        primary_key=True,
        default=lambda: str(uuid.uuid4()),
    )

    network_id: Mapped[str] = mapped_column(
        ForeignKey("networks.id", ondelete="CASCADE"),
        nullable=False,
        index=True,
    )

    name: Mapped[str] = mapped_column(
        String(100),
        nullable=False,
    )

    ip_address: Mapped[str | None] = mapped_column(
        String(45),
        nullable=True,
    )

    mac_address: Mapped[str | None] = mapped_column(
        String(32),
        nullable=True,
    )

    interface_type: Mapped[str | None] = mapped_column(
        String(40),
        nullable=True,
    )

    is_enabled: Mapped[bool] = mapped_column(
        Boolean,
        default=True,
        nullable=False,
    )

    created_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True),
        default=utc_now,
        nullable=False,
    )

    network: Mapped["Network"] = relationship(
        back_populates="interfaces",
    )
