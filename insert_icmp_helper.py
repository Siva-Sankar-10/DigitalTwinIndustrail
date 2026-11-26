from pathlib import Path

path = Path("app/services/device_registry.py")
source = path.read_text(encoding="utf-8")

if "def has_three_consecutive_icmp_misses(" in source:
    print("Helper already exists. No changes made.")
    raise SystemExit(0)

anchor = "\ndef reconcile_device_statuses(db: Session, network_id=None, now=None):"

helper = '''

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
'''

if source.count(anchor) != 1:
    raise SystemExit("Could not uniquely locate reconciliation function. No changes made.")

source = source.replace(anchor, helper + anchor, 1)
path.write_text(source, encoding="utf-8")

print("Inserted has_three_consecutive_icmp_misses successfully.")
