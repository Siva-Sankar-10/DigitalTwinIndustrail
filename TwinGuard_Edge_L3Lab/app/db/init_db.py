from sqlalchemy import inspect, text

from app.db.base import Base
from app.db.session import engine
from app import models


def initialize_database():
    Base.metadata.create_all(bind=engine)
    _upgrade_network_table()
    print("TwinGuard Edge database initialized successfully.")


def _upgrade_network_table():
    """Additive migration for installations created before network history."""
    inspector = inspect(engine)
    if "networks" not in inspector.get_table_names():
        return

    existing = {column["name"] for column in inspector.get_columns("networks")}
    additions = {
        "identity_key": "VARCHAR(300)",
        "last_scan_at": "DATETIME",
        "last_scan_interface": "VARCHAR(100)",
        "last_scan_device_count": "INTEGER",
        "last_scan_targets": "INTEGER",
        "last_scan_status": "VARCHAR(30)",
    }

    with engine.begin() as connection:
        for name, sql_type in additions.items():
            if name not in existing:
                connection.execute(
                    text(f"ALTER TABLE networks ADD COLUMN {name} {sql_type}")
                )


if __name__ == "__main__":
    initialize_database()
