from app.services.network_discovery import is_excluded_hyperv_interface
from app.api.routes.sandbox import SCENARIO_GUIDANCE


def test_hyperv_virtual_ethernet_is_excluded_but_physical_wifi_is_kept():
    assert is_excluded_hyperv_interface("vEthernet (Default Switch)")
    assert is_excluded_hyperv_interface("Hyper-V Virtual Ethernet Adapter")
    assert not is_excluded_hyperv_interface("Wi-Fi")
    assert not is_excluded_hyperv_interface("Ethernet")


def test_each_sandbox_scenario_has_operational_guidance():
    expected = {
        "router_failure",
        "switch_uplink_failure",
        "host_failure",
        "dns_failure",
        "virtual_port_failure",
    }
    assert set(SCENARIO_GUIDANCE) == expected
    for scenario in SCENARIO_GUIDANCE.values():
        assert scenario["what_happens"]
        assert scenario["expected_symptoms"]
        assert scenario["recommended_checks"]
        assert scenario["recovery_guidance"]
