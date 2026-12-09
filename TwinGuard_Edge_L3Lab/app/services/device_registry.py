import json

from dataclasses import dataclass
from datetime import datetime, timedelta, timezone

from sqlalchemy import or_
from sqlalchemy.orm import Session, selectinload

from app.models import Device, DeviceInterface, DeviceObservation, Network
from app.services.device_identity import (
    IdentityMatchDecision,
    IdentityAttributes,
    evaluate_identity_match,
    normalize_hostname,
    normalize_ip_address,
    normalize_mac_address,
)


POSITIVE_REACHABILITY_SOURCES = {
    "local_interface",
    "icmp_arp",
    "icmp",
}

MIN_REACHABILITY_CONFIDENCE = 70
REACHABILITY_MAX_AGE = timedelta(minutes=5)


def utc_now():
    return datetime.now(timezone.utc)


def as_utc(value):
    if value.tzinfo is None:
        return value.replace(tzinfo=timezone.utc)
    return value.astimezone(timezone.utc)


def is_fresh_positive_observation(source, confidence, observed_at, now=None):
    now = now or utc_now()

    if source not in POSITIVE_REACHABILITY_SOURCES:
        return False

    if confidence < MIN_REACHABILITY_CONFIDENCE:
        return False

    observed = as_utc(observed_at)
    current = as_utc(now)

    return current - REACHABILITY_MAX_AGE <= observed <= current



def has_three_consecutive_icmp_misses(db: Session, device_id: str) -> bool:
    """
    Return True when the three latest reachability probe events
    for a device are all failed ICMP probes.
    """
    probe_sources = ("icmp_miss", "icmp", "icmp_arp")

    events = (
        db.query(DeviceObservation.source)
        .filter(
            DeviceObservation.device_id == device_id,
            DeviceObservation.source.in_(probe_sources),
        )
        .order_by(
            DeviceObservation.observed_at.desc(),
            DeviceObservation.id.desc(),
        )
        .limit(3)
        .all()
    )

    return len(events) == 3 and all(
        event[0] == "icmp_miss" for event in events
    )

def reconcile_device_statuses(db: Session, network_id=None, now=None):
    """
    Reconcile reachability status using only recorded positive evidence.

    Offline is preserved because stale positive evidence is not proof
    that an endpoint is offline.
    """
    current = as_utc(now or utc_now())
    cutoff = current - REACHABILITY_MAX_AGE

    query = db.query(Device)

    if network_id:
        query = query.filter(Device.network_id == network_id)

    devices = query.all()

    counts = {
        "active": 0,
        "cached": 0,
        "unknown": 0,
        "offline": 0,
    }
    changed = 0

    for device in devices:
        # Preserve offline only when another trusted mechanism has set it.
        if device.status == "offline":
            counts["offline"] += 1
            continue

        timestamp = device.last_positive_seen_at

        if timestamp is None:
            expected_status = "unknown"
        elif has_three_consecutive_icmp_misses(db, device.id):
            expected_status = "cached"
        else:
            positive_time = as_utc(timestamp)

            if positive_time > current:
                expected_status = "unknown"
            elif positive_time >= cutoff:
                expected_status = "active"
            else:
                expected_status = "cached"

        if device.status != expected_status:
            device.status = expected_status
            device.updated_at = current
            changed += 1

        counts[expected_status] += 1

    return {
        "total_devices": len(devices),
        "changed_devices": changed,
        "status_counts": counts,
    }


@dataclass(frozen=True)
class DeviceRegistrationResult:
    decision: IdentityMatchDecision
    device: Device | None
    created: bool
    candidate_device_ids: tuple[str, ...] = ()
    message: str = ""


def normalize_optional(value, normalizer, field_name):
    if value is None or not value.strip():
        return None

    result = normalizer(value)

    if result is None:
        raise ValueError(f"Invalid {field_name}")

    return result


def register_device_observation(
    db: Session,
    *,
    network_id: str,
    source: str,
    confidence: int,
    mac_address: str | None = None,
    ip_address: str | None = None,
    hostname: str | None = None,
    vendor: str | None = None,
    device_type: str = "unknown",
    details: str | None = None,
    observed_at: datetime | None = None,
) -> DeviceRegistrationResult:

    if not network_id or not network_id.strip():
        raise ValueError("network_id is required")

    source = source.strip() if isinstance(source, str) else ""

    if not source or len(source) > 60:
        raise ValueError("source must contain 1 to 60 characters")

    if (
        not isinstance(confidence, int)
        or isinstance(confidence, bool)
        or not 0 <= confidence <= 100
    ):
        raise ValueError("confidence must be an integer from 0 to 100")

    if not isinstance(device_type, str) or not device_type.strip():
        raise ValueError("device_type is required")

    device_type = device_type.strip().lower()

    if len(device_type) > 60:
        raise ValueError("device_type cannot exceed 60 characters")

    if vendor is not None:
        vendor = vendor.strip() or None
        if vendor and len(vendor) > 120:
            raise ValueError("vendor cannot exceed 120 characters")

    mac = normalize_optional(
        mac_address, normalize_mac_address, "MAC address"
    )
    ip = normalize_optional(
        ip_address, normalize_ip_address, "IP address"
    )
    host = normalize_optional(
        hostname, normalize_hostname, "hostname"
    )

    if not any((mac, ip, host)):
        raise ValueError("At least one valid device identifier is required")

    observed_at = observed_at or utc_now()

    if observed_at.tzinfo is None or observed_at.utcoffset() is None:
        raise ValueError("observed_at must be timezone-aware")

    observed_at = as_utc(observed_at)
    now = utc_now()

    network = db.get(Network, network_id)

    if network is None:
        raise LookupError("Network does not exist")

    incoming = IdentityAttributes(
        network_id=network_id,
        mac_address=mac,
        ip_address=ip,
        hostname=host,
    )

    # Retrieve only devices that match at least one supplied identifier.
    candidate_conditions = []

    if mac:
        candidate_conditions.append(
            Device.interfaces.any(
                DeviceInterface.mac_address == mac
            )
        )

    if ip:
        candidate_conditions.append(
            Device.interfaces.any(
                DeviceInterface.ip_address == ip
            )
        )

    if host:
        candidate_conditions.append(Device.hostname == host)

    candidates = (
        db.query(Device)
        .options(selectinload(Device.interfaces))
        .filter(
            Device.network_id == network_id,
            or_(*candidate_conditions),
        )
        .all()
    )

    strong_matches = set()
    review_matches = set()

    for candidate_device in candidates:
        candidate_interfaces = candidate_device.interfaces or [None]

        for candidate_interface in candidate_interfaces:
            candidate = IdentityAttributes(
                network_id=network_id,
                mac_address=(
                    candidate_interface.mac_address
                    if candidate_interface else None
                ),
                ip_address=(
                    candidate_interface.ip_address
                    if candidate_interface else None
                ),
                hostname=candidate_device.hostname,
            )

            decision = evaluate_identity_match(incoming, candidate)

            if decision == IdentityMatchDecision.STRONG_MATCH:
                strong_matches.add(candidate_device.id)

            elif decision == IdentityMatchDecision.REVIEW_REQUIRED:
                review_matches.add(candidate_device.id)

    if len(strong_matches) > 1:
        return DeviceRegistrationResult(
            decision=IdentityMatchDecision.REVIEW_REQUIRED,
            device=None,
            created=False,
            candidate_device_ids=tuple(sorted(strong_matches)),
            message="Multiple device records share this MAC address.",
        )

    if len(strong_matches) == 1:
        device_id = next(iter(strong_matches))

        device = next(
            item for item in candidates
            if item.id == device_id
        )

        matched_interfaces = [
            item
            for item in device.interfaces
            if normalize_mac_address(item.mac_address) == mac
        ]

        if not matched_interfaces:
            return DeviceRegistrationResult(
                decision=IdentityMatchDecision.REVIEW_REQUIRED,
                device=None,
                created=False,
                candidate_device_ids=(device_id,),
                message="MAC match could not be resolved to an interface.",
            )

        matched_interfaces.sort(key=lambda item: not item.is_primary)
        interface = matched_interfaces[0]

        # Check IP ownership independently of the candidate set.
        ip_conflicts = set()

        if ip:
            conflicts = (
                db.query(DeviceInterface.device_id)
                .join(Device, Device.id == DeviceInterface.device_id)
                .filter(
                    Device.network_id == network_id,
                    DeviceInterface.ip_address == ip,
                    DeviceInterface.device_id != device_id,
                )
                .all()
            )

            ip_conflicts = {row[0] for row in conflicts}

        if ip_conflicts:
            return DeviceRegistrationResult(
                decision=IdentityMatchDecision.REVIEW_REQUIRED,
                device=None,
                created=False,
                candidate_device_ids=tuple(
                    sorted({device_id} | ip_conflicts)
                ),
                message="The observed IP address is assigned to another device.",
            )

        previous_ip = interface.ip_address
        previous_hostname = device.hostname

        device.identity_state = "identified"

        fresh_positive = is_fresh_positive_observation(
            source,
            confidence,
            observed_at,
            now,
        )

        # Old observations remain in history but cannot overwrite
        # current interface or device information.
        if (
            device.last_seen_at is None
            or observed_at >= as_utc(device.last_seen_at)
        ):
            interface.mac_address = mac

            if ip:
                interface.ip_address = ip

            if host:
                device.hostname = host

            if vendor and not device.vendor:
                device.vendor = vendor

            if (
                device.device_type == "unknown"
                and device_type != "unknown"
            ):
                device.device_type = device_type

            if (
                device.last_seen_at is None
                or observed_at > as_utc(device.last_seen_at)
            ):
                device.last_seen_at = observed_at

        # Track positive reachability independently from general last-seen.
        # Never allow an older positive observation to move this timestamp
        # backwards.
        if fresh_positive and (
            device.last_positive_seen_at is None
            or observed_at > as_utc(device.last_positive_seen_at)
        ):
            device.last_positive_seen_at = observed_at
            device.status = "active"

        if (
            device.first_seen_at is None
            or observed_at < as_utc(device.first_seen_at)
        ):
            device.first_seen_at = observed_at

        device.updated_at = now
        created = False

    elif review_matches:
        return DeviceRegistrationResult(
            decision=IdentityMatchDecision.REVIEW_REQUIRED,
            device=None,
            created=False,
            candidate_device_ids=tuple(sorted(review_matches)),
            message=(
                "IP or hostname overlaps an existing device. "
                "Identity review is required."
            ),
        )

    else:
        created = True
        previous_ip = None
        previous_hostname = None

        fresh_positive = is_fresh_positive_observation(
            source,
            confidence,
            observed_at,
            now,
        )

        device = Device(
            network_id=network_id,
            hostname=host,
            vendor=vendor,
            device_type=device_type,
            identity_state="new",
            status="active" if fresh_positive else "unknown",
            trust_state="untrusted",
            first_seen_at=observed_at,
            last_seen_at=observed_at,
            last_positive_seen_at=(
                observed_at if fresh_positive else None
            ),
            created_at=now,
            updated_at=now,
        )

        db.add(device)
        db.flush()

        if mac or ip:
            interface = DeviceInterface(
                device_id=device.id,
                mac_address=mac,
                ip_address=ip,
                is_primary=True,
                created_at=now,
            )
            db.add(interface)

    observation_details = {
        "collector_details": details,
        "normalized_mac": mac,
        "normalized_ip": ip,
        "normalized_hostname": host,
        "previous_ip": previous_ip,
        "previous_hostname": previous_hostname,
        "created": created,
        "reachability_evidence": is_fresh_positive_observation(
            source,
            confidence,
            observed_at,
            now,
        ),
    }

    observation = DeviceObservation(
        device_id=device.id,
        source=source,
        confidence=confidence,
        details=json.dumps(observation_details),
        observed_at=observed_at,
    )

    db.add(observation)
    db.flush()

    return DeviceRegistrationResult(
        decision=(
            IdentityMatchDecision.NO_MATCH
            if created else IdentityMatchDecision.STRONG_MATCH
        ),
        device=device,
        created=created,
        message=(
            "New device registered."
            if created else "Existing device updated."
        ),
    )