"""Provision an application account locally: python -m app.create_user NAME ROLE"""

import getpass
import re
import sys

from sqlalchemy.exc import IntegrityError

from app.db.init_db import initialize_database
from app.db.session import SessionLocal
from app.models.accounts import AppUser
from app.services.user_auth import hash_password


ROLES = {"viewer", "analyst", "network_admin", "admin"}


def main() -> int:
    if len(sys.argv) != 3:
        print("Usage: python -m app.create_user USERNAME ROLE")
        return 2
    username = sys.argv[1].strip().casefold()
    role = sys.argv[2].strip().casefold()
    if not re.fullmatch(r"[a-z0-9_.@-]{3,120}", username):
        print("Username must be 3-120 letters, digits, or . _ @ - characters.")
        return 2
    if role not in ROLES:
        print("Role must be one of: " + ", ".join(sorted(ROLES)))
        return 2

    password = getpass.getpass("New password (12+ characters): ")
    confirmation = getpass.getpass("Repeat password: ")
    if password != confirmation:
        print("Passwords did not match.")
        return 2
    try:
        verifier = hash_password(password)
    except ValueError as exc:
        print(str(exc))
        return 2

    initialize_database()
    db = SessionLocal()
    try:
        db.add(AppUser(username=username, password_verifier=verifier, role=role))
        db.commit()
    except IntegrityError:
        db.rollback()
        print("That username already exists.")
        return 1
    finally:
        db.close()
    print(f"Created {role} account: {username}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
