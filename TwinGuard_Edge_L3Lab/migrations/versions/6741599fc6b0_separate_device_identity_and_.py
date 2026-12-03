
"""separate device identity and reachability status

Revision ID: 6741599fc6b0
Revises: 64ad0104d498
"""

from typing import Sequence, Union

from alembic import op
import sqlalchemy as sa


revision: str = "6741599fc6b0"
down_revision: Union[str, Sequence[str], None] = "64ad0104d498"
branch_labels: Union[str, Sequence[str], None] = None
depends_on: Union[str, Sequence[str], None] = None


def upgrade() -> None:
    # Add identity_state while preserving existing device records.
    op.add_column(
        "devices",
        sa.Column(
            "identity_state",
            sa.String(length=30),
            nullable=False,
            server_default="new",
        ),
    )

    # Preserve the previous identity meaning of existing statuses.
    op.execute(
        """
        UPDATE devices
        SET identity_state = CASE
            WHEN status = 'active' THEN 'identified'
            WHEN status = 'new' THEN 'new'
            ELSE 'new'
        END
        """
    )

    # Historical observations cannot establish current reachability.
    op.execute(
        """
        UPDATE devices
        SET status = 'unknown'
        """
    )

    op.create_index(
        "ix_devices_identity_state",
        "devices",
        ["identity_state"],
        unique=False,
    )


def downgrade() -> None:
    op.drop_index(
        "ix_devices_identity_state",
        table_name="devices",
    )

    # Restore the previous status convention as closely as possible.
    op.execute(
        """
        UPDATE devices
        SET status = CASE
            WHEN identity_state = 'identified' THEN 'active'
            ELSE 'new'
        END
        """
    )

    op.drop_column("devices", "identity_state")
