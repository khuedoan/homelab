#!/usr/bin/env python3

import base64
import json
import os
import ssl
import sys
import urllib.error
import urllib.request


def required(name):
    value = os.environ.get(name)
    if not value:
        raise RuntimeError(f"Missing required environment variable: {name}")
    return value


def request_json(url, api_key, api_secret, insecure, method="GET", payload=None):
    auth = base64.b64encode(f"{api_key}:{api_secret}".encode()).decode()
    headers = {
        "Authorization": f"Basic {auth}",
        "Accept": "application/json",
    }
    data = None
    if payload is not None:
        headers["Content-Type"] = "application/json"
        data = json.dumps(payload).encode()

    request = urllib.request.Request(url, data=data, headers=headers, method=method)
    context = ssl._create_unverified_context() if insecure else ssl.create_default_context()

    try:
        with urllib.request.urlopen(request, context=context) as response:
            body = response.read().decode()
            return json.loads(body) if body else {}
    except urllib.error.HTTPError as error:
        detail = error.read().decode(errors="replace")
        raise RuntimeError(
            f"OPNsense API returned HTTP {error.code} for {method} {url}: {detail}"
        ) from error
    except urllib.error.URLError as error:
        raise RuntimeError(f"OPNsense API request failed for {method} {url}: {error}") from error


def selected(value):
    if isinstance(value, dict):
        return value.get("selected") in (1, "1", True)
    return value in (1, "1", True)


def lan_selected(interfaces):
    if isinstance(interfaces, dict):
        return selected(interfaces.get("lan"))
    if isinstance(interfaces, list):
        return "lan" in interfaces
    return False


def selected_value(value):
    if isinstance(value, dict):
        for key, item in value.items():
            if selected(item):
                return key
    return ""


def selected_values(value):
    if isinstance(value, dict):
        return ",".join(key for key, item in value.items() if selected(item))
    return ""


def desired_state(valid_lifetime):
    return {
        "general": {
            "enabled": "1",
            "manual_config": "0",
            "interfaces": ["lan"],
            "service_sockets_max_retries": "",
            "service_sockets_retry_wait_time": "",
            "valid_lifetime": valid_lifetime,
            "decline_probation_period": "",
            "fwrules": "1",
            "dhcp_socket_type": "raw",
            "compatibility": [],
        },
        "lexpire": {
            "hold_reclaimed_time": "",
            "reclaim_timer_wait_time": "",
            "flush_reclaimed_timer_wait_time": "",
            "max_reclaim_time": "",
            "max_reclaim_leases": "",
            "unwarned_reclaim_cycles": "",
        },
        "ha": {
            "enabled": "0",
            "this_server_name": "",
            "max_unacked_clients": "2",
        },
    }


def enable_lan_form_payload(valid_lifetime):
    desired = desired_state(valid_lifetime)

    return {
        "general": {
            "enabled": desired["general"]["enabled"],
            "manual_config": desired["general"]["manual_config"],
            "interfaces": "lan",
            "service_sockets_max_retries": desired["general"][
                "service_sockets_max_retries"
            ],
            "service_sockets_retry_wait_time": desired["general"][
                "service_sockets_retry_wait_time"
            ],
            "valid_lifetime": desired["general"]["valid_lifetime"],
            "decline_probation_period": desired["general"]["decline_probation_period"],
            "fwrules": desired["general"]["fwrules"],
            "dhcp_socket_type": desired["general"]["dhcp_socket_type"],
            "compatibility": "",
        },
        "lexpire": {
            "hold_reclaimed_time": desired["lexpire"]["hold_reclaimed_time"],
            "reclaim_timer_wait_time": desired["lexpire"]["reclaim_timer_wait_time"],
            "flush_reclaimed_timer_wait_time": desired["lexpire"][
                "flush_reclaimed_timer_wait_time"
            ],
            "max_reclaim_time": desired["lexpire"]["max_reclaim_time"],
            "max_reclaim_leases": desired["lexpire"]["max_reclaim_leases"],
            "unwarned_reclaim_cycles": desired["lexpire"]["unwarned_reclaim_cycles"],
        },
        "ha": {
            "enabled": desired["ha"]["enabled"],
            "this_server_name": desired["ha"]["this_server_name"],
            "max_unacked_clients": desired["ha"]["max_unacked_clients"],
        },
    }


def set_dhcpv4(url, api_key, api_secret, insecure, payload):
    try:
        return request_json(
            url,
            api_key,
            api_secret,
            insecure,
            method="POST",
            payload=payload,
        )
    except RuntimeError as error:
        if "HTTP 500" in str(error):
            raise RuntimeError(
                "OPNsense /api/kea/dhcpv4/set returned HTTP 500. "
                "The exact GUI form payload did not set the Kea service enable/interface "
                "fields. Enable Kea manually under Services > Kea DHCP > DHCPv4: "
                "check Enabled, select LAN, and apply. Then rerun this script."
            ) from error
        raise


def current_matches_desired(current, valid_lifetime):
    dhcpv4 = current.get("dhcpv4", {})
    general = dhcpv4.get("general", {})
    lexpire = dhcpv4.get("lexpire", {})
    ha = dhcpv4.get("ha", {})
    desired = desired_state(valid_lifetime)

    interfaces = general.get("interfaces", {})
    selected_interfaces = (
        sorted(key for key, item in interfaces.items() if selected(item))
        if isinstance(interfaces, dict)
        else []
    )

    checks = {
        "enabled": general.get("enabled") in (1, "1", True),
        "interfaces": selected_interfaces == desired["general"]["interfaces"],
        "manual_config": general.get("manual_config") in (0, "0", False),
        "service_sockets_max_retries": general.get("service_sockets_max_retries", "")
        == desired["general"]["service_sockets_max_retries"],
        "service_sockets_retry_wait_time": general.get(
            "service_sockets_retry_wait_time", ""
        )
        == desired["general"]["service_sockets_retry_wait_time"],
        "valid_lifetime": str(general.get("valid_lifetime", "")) == valid_lifetime,
        "decline_probation_period": general.get("decline_probation_period", "")
        == desired["general"]["decline_probation_period"],
        "fwrules": general.get("fwrules") in (1, "1", True),
        "dhcp_socket_type": selected_value(general.get("dhcp_socket_type", {}))
        == desired["general"]["dhcp_socket_type"],
        "compatibility": selected_values(general.get("compatibility", {})) == "",
        "hold_reclaimed_time": lexpire.get("hold_reclaimed_time", "")
        == desired["lexpire"]["hold_reclaimed_time"],
        "reclaim_timer_wait_time": lexpire.get("reclaim_timer_wait_time", "")
        == desired["lexpire"]["reclaim_timer_wait_time"],
        "flush_reclaimed_timer_wait_time": lexpire.get(
            "flush_reclaimed_timer_wait_time", ""
        )
        == desired["lexpire"]["flush_reclaimed_timer_wait_time"],
        "max_reclaim_time": lexpire.get("max_reclaim_time", "")
        == desired["lexpire"]["max_reclaim_time"],
        "max_reclaim_leases": lexpire.get("max_reclaim_leases", "")
        == desired["lexpire"]["max_reclaim_leases"],
        "unwarned_reclaim_cycles": lexpire.get("unwarned_reclaim_cycles", "")
        == desired["lexpire"]["unwarned_reclaim_cycles"],
        "ha_enabled": ha.get("enabled") in (0, "0", False),
        "ha_this_server_name": ha.get("this_server_name", "")
        == desired["ha"]["this_server_name"],
        "ha_max_unacked_clients": str(ha.get("max_unacked_clients", ""))
        == desired["ha"]["max_unacked_clients"],
    }
    return checks


def main():
    uri = required("OPNSENSE_URI").rstrip("/")
    api_key = required("OPNSENSE_API_KEY")
    api_secret = required("OPNSENSE_API_SECRET")
    insecure = os.environ.get("OPNSENSE_INSECURE", "0") == "1"
    valid_lifetime = os.environ.get("OPNSENSE_KEA_VALID_LIFETIME", "86400")

    get_url = f"{uri}/api/kea/dhcpv4/get"
    set_url = f"{uri}/api/kea/dhcpv4/set"
    reconfigure_url = f"{uri}/api/kea/service/reconfigure"

    current = request_json(get_url, api_key, api_secret, insecure)
    dhcpv4 = current.get("dhcpv4")
    if not isinstance(dhcpv4, dict):
        raise RuntimeError("OPNsense API response did not contain dhcpv4 settings")

    checks = current_matches_desired(current, valid_lifetime)
    if all(checks.values()):
        print("Kea DHCPv4 desired global state already matches.")
        return

    mismatches = ", ".join(key for key, value in checks.items() if not value)
    print(f"Updating Kea DHCPv4 global settings: {mismatches}", file=sys.stderr)

    response = set_dhcpv4(
        set_url,
        api_key,
        api_secret,
        insecure,
        {"dhcpv4": enable_lan_form_payload(valid_lifetime)},
    )
    if response.get("result") != "saved":
        raise RuntimeError(f"Kea DHCPv4 desired-state update failed: {response}")

    reconfigure = request_json(
        reconfigure_url,
        api_key,
        api_secret,
        insecure,
        method="POST",
        payload={},
    )
    if reconfigure.get("status") != "ok":
        raise RuntimeError(f"Kea DHCPv4 reconfigure failed: {reconfigure}")

    verified = request_json(get_url, api_key, api_secret, insecure)
    verified_checks = current_matches_desired(verified, valid_lifetime)
    if not all(verified_checks.values()):
        mismatches = ", ".join(
            key for key, value in verified_checks.items() if not value
        )
        raise RuntimeError(
            f"Kea DHCPv4 desired-state verification failed: {mismatches}"
        )

    print("Updated and verified Kea DHCPv4 desired global state.")


if __name__ == "__main__":
    try:
        main()
    except Exception as error:
        print(f"Error: {error}", file=sys.stderr)
        sys.exit(1)
