import pytest

from app.services.device_identity import (
    IdentityAttributes,
    IdentityMatchDecision,
    evaluate_identity_match,
    normalize_hostname,
    normalize_ip_address,
    normalize_mac_address,
)


def test_normalize_colon_mac():
    assert normalize_mac_address("AA:BB:CC:DD:EE:FF") == "aa:bb:cc:dd:ee:ff"


def test_normalize_hyphen_mac():
    assert normalize_mac_address("AA-BB-CC-DD-EE-FF") == "aa:bb:cc:dd:ee:ff"


def test_normalize_cisco_mac():
    assert normalize_mac_address("aabb.ccdd.eeff") == "aa:bb:cc:dd:ee:ff"


def test_reject_invalid_mac():
    assert normalize_mac_address("invalid-mac") is None


def test_reject_multicast_mac():
    assert normalize_mac_address("01:00:5e:00:00:01") is None


def test_normalize_ipv4():
    assert normalize_ip_address("192.168.001.001") is None
    assert normalize_ip_address("192.168.1.10") == "192.168.1.10"


def test_normalize_ipv6():
    assert normalize_ip_address("2001:0DB8:0000:0000:0000:0000:0000:0001") == "2001:db8::1"


def test_reject_invalid_ip():
    assert normalize_ip_address("999.999.999.999") is None


def test_normalize_hostname():
    assert normalize_hostname("  LAPTOP-01.LOCAL. ") == "laptop-01.local"


def test_reject_invalid_hostname():
    assert normalize_hostname("invalid hostname") is None


def test_exact_mac_same_network_is_strong_match():
    observation = IdentityAttributes(
        network_id="network-1",
        mac_address="AA-BB-CC-DD-EE-FF",
        ip_address="192.168.1.20",
        hostname="laptop-01",
    )

    candidate = IdentityAttributes(
        network_id="network-1",
        mac_address="aa:bb:cc:dd:ee:ff",
        ip_address="192.168.1.30",
        hostname="laptop-01",
    )

    assert evaluate_identity_match(
        observation, candidate
    ) == IdentityMatchDecision.STRONG_MATCH


def test_different_networks_never_match():
    observation = IdentityAttributes(
        network_id="network-1",
        mac_address="aa:bb:cc:dd:ee:ff",
    )

    candidate = IdentityAttributes(
        network_id="network-2",
        mac_address="aa:bb:cc:dd:ee:ff",
    )

    assert evaluate_identity_match(
        observation, candidate
    ) == IdentityMatchDecision.NO_MATCH


def test_same_ip_and_hostname_require_review():
    observation = IdentityAttributes(
        network_id="network-1",
        ip_address="192.168.1.20",
        hostname="laptop-01",
    )

    candidate = IdentityAttributes(
        network_id="network-1",
        ip_address="192.168.1.20",
        hostname="LAPTOP-01",
    )

    assert evaluate_identity_match(
        observation, candidate
    ) == IdentityMatchDecision.REVIEW_REQUIRED


def test_ip_alone_requires_review():
    observation = IdentityAttributes(
        network_id="network-1",
        ip_address="192.168.1.20",
    )

    candidate = IdentityAttributes(
        network_id="network-1",
        ip_address="192.168.1.20",
    )

    assert evaluate_identity_match(
        observation, candidate
    ) == IdentityMatchDecision.REVIEW_REQUIRED

def test_hostname_alone_requires_review():
    observation = IdentityAttributes(
        network_id="network-1",
        hostname="laptop-01",
    )

    candidate = IdentityAttributes(
        network_id="network-1",
        hostname="laptop-01",
    )

    assert evaluate_identity_match(
        observation, candidate
    ) == IdentityMatchDecision.REVIEW_REQUIRED

def test_empty_observation_is_insufficient():
    observation = IdentityAttributes(network_id="network-1")
    candidate = IdentityAttributes(network_id="network-1")

    assert evaluate_identity_match(
        observation, candidate
    ) == IdentityMatchDecision.INSUFFICIENT_EVIDENCE

