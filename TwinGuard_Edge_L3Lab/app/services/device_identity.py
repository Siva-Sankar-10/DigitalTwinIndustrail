import ipaddress
import re

from dataclasses import dataclass
from enum import Enum


class IdentityMatchDecision(str, Enum):
    STRONG_MATCH = "strong_match"
    REVIEW_REQUIRED = "review_required"
    NO_MATCH = "no_match"
    INSUFFICIENT_EVIDENCE = "insufficient_evidence"


@dataclass(frozen=True)
class IdentityAttributes:
    network_id: str | None = None
    mac_address: str | None = None
    ip_address: str | None = None
    hostname: str | None = None


def normalize_mac_address(value: str | None) -> str | None:
    if not value:
        return None

    compact = re.sub(r"[:.\-]", "", value.strip().lower())

    if re.fullmatch(r"[0-9a-f]{12}", compact) is None:
        return None

    first_octet = int(compact[:2], 16)

    if first_octet & 1 or compact == "000000000000":
        return None

    return ":".join(
        compact[index:index + 2]
        for index in range(0, 12, 2)
    )


def normalize_ip_address(value: str | None) -> str | None:
    if not value:
        return None

    candidate = value.strip()

    if candidate.startswith("[") and candidate.endswith("]"):
        candidate = candidate[1:-1]

    try:
        return ipaddress.ip_address(candidate).compressed
    except ValueError:
        return None


def normalize_hostname(value: str | None) -> str | None:
    if not value:
        return None

    candidate = value.strip().rstrip(".")

    if not candidate or any(character.isspace() for character in candidate):
        return None

    try:
        normalized = candidate.encode("idna").decode("ascii").lower()
    except UnicodeError:
        return None

    if len(normalized) > 253:
        return None

    labels = normalized.split(".")

    if any(
        re.fullmatch(r"[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?", label) is None
        for label in labels
    ):
        return None

    return normalized


def evaluate_identity_match(
    observation: IdentityAttributes,
    candidate: IdentityAttributes,
) -> IdentityMatchDecision:

    if not observation.network_id or not candidate.network_id:
        return IdentityMatchDecision.INSUFFICIENT_EVIDENCE

    if observation.network_id != candidate.network_id:
        return IdentityMatchDecision.NO_MATCH

    observed_mac = normalize_mac_address(observation.mac_address)
    candidate_mac = normalize_mac_address(candidate.mac_address)

    observed_ip = normalize_ip_address(observation.ip_address)
    candidate_ip = normalize_ip_address(candidate.ip_address)

    observed_hostname = normalize_hostname(observation.hostname)
    candidate_hostname = normalize_hostname(candidate.hostname)

    if not any((observed_mac, observed_ip, observed_hostname)):
        return IdentityMatchDecision.INSUFFICIENT_EVIDENCE

    if observed_mac and candidate_mac and observed_mac == candidate_mac:
        return IdentityMatchDecision.STRONG_MATCH

    same_ip = (
        observed_ip is not None
        and candidate_ip is not None
        and observed_ip == candidate_ip
    )

    same_hostname = (
        observed_hostname is not None
        and candidate_hostname is not None
        and observed_hostname == candidate_hostname
    )

    if same_ip or same_hostname:
        return IdentityMatchDecision.REVIEW_REQUIRED

    return IdentityMatchDecision.NO_MATCH
