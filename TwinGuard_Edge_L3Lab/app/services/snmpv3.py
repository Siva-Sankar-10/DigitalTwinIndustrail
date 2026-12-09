"""Bounded read-only SNMPv3 polling for explicitly configured lab devices."""

from __future__ import annotations

import asyncio
from dataclasses import dataclass

from pysnmp.hlapi.v3arch.asyncio import (
    ContextData,
    ObjectIdentity,
    ObjectType,
    SnmpEngine,
    UdpTransportTarget,
    USM_AUTH_HMAC192_SHA256,
    USM_AUTH_HMAC256_SHA384,
    USM_AUTH_HMAC384_SHA512,
    USM_PRIV_CFB128_AES,
    UsmUserData,
    get_cmd,
    walk_cmd,
)


AUTH_PROTOCOLS = {
    "SHA256": USM_AUTH_HMAC192_SHA256,
    "SHA384": USM_AUTH_HMAC256_SHA384,
    "SHA512": USM_AUTH_HMAC384_SHA512,
}

# System group, IF-MIB, and the widely implemented IP-MIB route table.
SYSTEM_OIDS = {
    "sys_description": "1.3.6.1.2.1.1.1.0",
    "sys_name": "1.3.6.1.2.1.1.5.0",
    "sys_uptime_ticks": "1.3.6.1.2.1.1.3.0",
}
INTERFACE_COLUMNS = {
    "description": "1.3.6.1.2.1.2.2.1.2",
    "admin_status": "1.3.6.1.2.1.2.2.1.7",
    "operational_status": "1.3.6.1.2.1.2.2.1.8",
}
ROUTE_COLUMNS = {
    "destination": "1.3.6.1.2.1.4.21.1.1",
    "interface_index": "1.3.6.1.2.1.4.21.1.2",
    "next_hop": "1.3.6.1.2.1.4.21.1.7",
    "mask": "1.3.6.1.2.1.4.21.1.11",
}
LLDP_LOCAL_PORT_DESCRIPTION = "1.0.8802.1.1.2.1.3.7.1.4"
LLDP_REMOTE_COLUMNS = {
    "chassis_id": "1.0.8802.1.1.2.1.4.1.1.5",
    "port_id": "1.0.8802.1.1.2.1.4.1.1.7",
    "port_description": "1.0.8802.1.1.2.1.4.1.1.8",
    "system_name": "1.0.8802.1.1.2.1.4.1.1.9",
    "system_description": "1.0.8802.1.1.2.1.4.1.1.10",
}
MAX_TABLE_ROWS = 64
POLL_DEADLINE_SECONDS = 30


@dataclass(frozen=True)
class SnmpV3Profile:
    address: str
    port: int
    security_name: str
    auth_protocol: str
    auth_secret: str
    privacy_secret: str


def _pretty(value) -> str:
    if hasattr(value, "prettyPrint"):
        return value.prettyPrint()
    return str(value)


async def _walk_column(engine, user, target, base_oid: str) -> tuple[dict[str, str], str | None]:
    values: dict[str, str] = {}
    try:
        async for indication, status, _index, var_binds in walk_cmd(
            engine,
            user,
            target,
            ContextData(),
            ObjectType(ObjectIdentity(base_oid)),
            lexicographicMode=False,
            maxRows=MAX_TABLE_ROWS,
            maxCalls=MAX_TABLE_ROWS,
            lookupMib=False,
        ):
            if indication:
                return values, "SNMP table query failed"
            if status:
                return values, "Device rejected an SNMP table query"
            for oid, value in var_binds:
                oid_text = _pretty(oid).lstrip(".")
                prefix = base_oid.lstrip(".") + "."
                if not oid_text.startswith(prefix):
                    continue
                values[oid_text[len(prefix):]] = _pretty(value)
    except Exception:
        return values, "SNMP table query failed"
    return values, None


async def _poll_snmpv3_read_only(profile: SnmpV3Profile) -> dict:
    """Read a small, fixed set of scalars, interfaces, and IPv4 routes.

    The function has no SET or arbitrary-OID operation. Table walks have a
    fixed row bound and network timeout; callers must enforce target allowlists.
    """
    if profile.auth_protocol not in AUTH_PROTOCOLS:
        raise ValueError("Unsupported SNMPv3 authentication protocol")
    if not 8 <= len(profile.auth_secret.encode("utf-8")) <= 32:
        raise ValueError("SNMPv3 authentication secret length is invalid")
    if not 8 <= len(profile.privacy_secret.encode("utf-8")) <= 32:
        raise ValueError("SNMPv3 privacy secret length is invalid")

    user = UsmUserData(
        profile.security_name,
        authKey=profile.auth_secret,
        privKey=profile.privacy_secret,
        authProtocol=AUTH_PROTOCOLS[profile.auth_protocol],
        privProtocol=USM_PRIV_CFB128_AES,
    )
    target = await UdpTransportTarget.create(
        (profile.address, profile.port),
        timeout=1.5,
        retries=1,
    )
    engine = SnmpEngine()
    try:
        indication, status, _index, var_binds = await get_cmd(
            engine,
            user,
            target,
            ContextData(),
            *[
                ObjectType(ObjectIdentity(oid))
                for oid in SYSTEM_OIDS.values()
            ],
            lookupMib=False,
        )
        if indication or status:
            raise RuntimeError("SNMPv3 system query failed")

        system_values = {
            name: _pretty(value)
            for name, (_oid, value) in zip(
                SYSTEM_OIDS,
                var_binds,
                strict=True,
            )
        }
        warnings: list[str] = []
        interface_columns: dict[str, dict[str, str]] = {}
        for name, oid in INTERFACE_COLUMNS.items():
            column, warning = await _walk_column(engine, user, target, oid)
            interface_columns[name] = column
            if warning and warning not in warnings:
                warnings.append(warning)

        interface_indexes = sorted(
            {
                suffix
                for column in interface_columns.values()
                for suffix in column
            },
            key=lambda value: int(value) if value.isdigit() else value,
        )
        interfaces = [
            {
                "index": index,
                "description": interface_columns["description"].get(index),
                "admin_status": interface_columns["admin_status"].get(index),
                "operational_status": interface_columns["operational_status"].get(index),
            }
            for index in interface_indexes
        ]

        route_columns: dict[str, dict[str, str]] = {}
        for name, oid in ROUTE_COLUMNS.items():
            column, warning = await _walk_column(engine, user, target, oid)
            route_columns[name] = column
            if warning and warning not in warnings:
                warnings.append(warning)

        route_indexes = sorted(
            {
                suffix
                for column in route_columns.values()
                for suffix in column
            }
        )
        routes = [
            {
                "destination": route_columns["destination"].get(index),
                "next_hop": route_columns["next_hop"].get(index),
                "mask": route_columns["mask"].get(index),
                "interface_index": route_columns["interface_index"].get(index),
            }
            for index in route_indexes
        ]

        local_port_descriptions, warning = await _walk_column(
            engine, user, target, LLDP_LOCAL_PORT_DESCRIPTION
        )
        if warning and warning not in warnings:
            warnings.append(warning)
        lldp_columns: dict[str, dict[str, str]] = {}
        for name, oid in LLDP_REMOTE_COLUMNS.items():
            column, warning = await _walk_column(engine, user, target, oid)
            lldp_columns[name] = column
            if warning and warning not in warnings:
                warnings.append(warning)

        neighbor_indexes = sorted(
            {
                suffix
                for column in lldp_columns.values()
                for suffix in column
            }
        )
        lldp_neighbors = []
        for suffix in neighbor_indexes:
            parts = suffix.split(".")
            if len(parts) >= 3:
                time_mark, local_port_index, remote_index = parts[-3:]
            else:
                time_mark = None
                local_port_index = parts[0]
                remote_index = parts[1] if len(parts) > 1 else ""
            lldp_neighbors.append(
                {
                    "local_port_index": local_port_index,
                    "time_mark": time_mark,
                    "local_port_description": local_port_descriptions.get(
                        local_port_index
                    ),
                    "remote_index": remote_index,
                    **{
                        name: column.get(suffix)
                        for name, column in lldp_columns.items()
                    },
                    "evidence_source": "LLDP-MIB",
                    "relationship_confidence": "observed",
                }
            )

        return {
            "system": system_values,
            "interfaces": interfaces,
            "ipv4_routes": routes,
            "lldp_neighbors": lldp_neighbors,
            "collection_mode": "snmpv3_auth_priv_read_only",
            "warnings": warnings,
        }
    finally:
        engine.close_dispatcher()


async def poll_snmpv3_read_only(profile: SnmpV3Profile) -> dict:
    """Enforce a total deadline across the bounded SNMPv3 inventory request."""
    return await asyncio.wait_for(
        _poll_snmpv3_read_only(profile),
        timeout=POLL_DEADLINE_SECONDS,
    )


async def probe_snmpv3_system(profile: SnmpV3Profile) -> dict | None:
    """Read only the fixed system scalars to identify an SNMPv3 agent."""
    if profile.auth_protocol not in AUTH_PROTOCOLS:
        raise ValueError("Unsupported SNMPv3 authentication protocol")
    if not 8 <= len(profile.auth_secret.encode("utf-8")) <= 32:
        raise ValueError("SNMPv3 authentication secret length is invalid")
    if not 8 <= len(profile.privacy_secret.encode("utf-8")) <= 32:
        raise ValueError("SNMPv3 privacy secret length is invalid")

    async def _probe() -> dict | None:
        user = UsmUserData(
            profile.security_name,
            authKey=profile.auth_secret,
            privKey=profile.privacy_secret,
            authProtocol=AUTH_PROTOCOLS[profile.auth_protocol],
            privProtocol=USM_PRIV_CFB128_AES,
        )
        target = await UdpTransportTarget.create(
            (profile.address, profile.port), timeout=1.0, retries=0
        )
        engine = SnmpEngine()
        try:
            indication, status, _index, var_binds = await get_cmd(
                engine,
                user,
                target,
                ContextData(),
                *[
                    ObjectType(ObjectIdentity(oid))
                    for oid in SYSTEM_OIDS.values()
                ],
                lookupMib=False,
            )
            if indication or status:
                return None
            return {
                name: _pretty(value)
                for name, (_oid, value) in zip(
                    SYSTEM_OIDS, var_binds, strict=True
                )
            }
        finally:
            engine.close_dispatcher()

    return await asyncio.wait_for(_probe(), timeout=4)
