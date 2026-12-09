"""add SNMPv3 managed network device inventory

Revision ID: 58d9bf44a120
Revises: 92048b5e380c
Create Date: 2026-12-02
"""

from typing import Sequence, Union

from alembic import op
import sqlalchemy as sa


revision: str = "58d9bf44a120"
down_revision: Union[str, Sequence[str], None] = "92048b5e380c"
branch_labels: Union[str, Sequence[str], None] = None
depends_on: Union[str, Sequence[str], None] = None


def upgrade() -> None:
    op.create_table(
        "managed_network_devices",
        sa.Column("id", sa.String(length=36), nullable=False),
        sa.Column("name", sa.String(length=120), nullable=False),
        sa.Column("address", sa.String(length=45), nullable=False),
        sa.Column("port", sa.Integer(), nullable=False),
        sa.Column("security_name", sa.String(length=64), nullable=False),
        sa.Column("auth_protocol", sa.String(length=20), nullable=False),
        sa.Column("auth_secret_env", sa.String(length=120), nullable=False),
        sa.Column("privacy_secret_env", sa.String(length=120), nullable=False),
        sa.Column("last_polled_at", sa.DateTime(timezone=True), nullable=True),
        sa.Column("last_status", sa.String(length=20), nullable=False),
        sa.Column("last_error", sa.String(length=300), nullable=True),
        sa.Column("latest_snapshot", sa.JSON(), nullable=True),
        sa.Column("created_at", sa.DateTime(timezone=True), nullable=False),
        sa.PrimaryKeyConstraint("id"),
        sa.UniqueConstraint("address"),
    )
    op.create_table(
        "managed_device_simulations",
        sa.Column("id", sa.String(length=36), nullable=False),
        sa.Column("device_id", sa.String(length=36), nullable=False),
        sa.Column("scenario", sa.String(length=40), nullable=False),
        sa.Column("parameters", sa.JSON(), nullable=False),
        sa.Column("result", sa.JSON(), nullable=False),
        sa.Column("created_by", sa.String(length=120), nullable=False),
        sa.Column("created_at", sa.DateTime(timezone=True), nullable=False),
        sa.ForeignKeyConstraint(["device_id"], ["managed_network_devices.id"], ondelete="CASCADE"),
        sa.PrimaryKeyConstraint("id"),
    )
    op.create_index(
        "ix_managed_device_simulations_device_id",
        "managed_device_simulations",
        ["device_id"],
    )


def downgrade() -> None:
    op.drop_index(
        "ix_managed_device_simulations_device_id",
        table_name="managed_device_simulations",
    )
    op.drop_table("managed_device_simulations")
    op.drop_table("managed_network_devices")
