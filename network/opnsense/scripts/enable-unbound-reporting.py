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


def enabled(value):
    return value in (1, "1", True)


def get_stats(current):
    unbound = current.get("unbound")
    if not isinstance(unbound, dict):
        raise RuntimeError("OPNsense API response did not contain unbound settings")
    general = unbound.get("general")
    if not isinstance(general, dict):
        raise RuntimeError("OPNsense API response did not contain unbound.general")
    return general.get("stats")


def main():
    uri = required("OPNSENSE_URI").rstrip("/")
    api_key = required("OPNSENSE_API_KEY")
    api_secret = required("OPNSENSE_API_SECRET")
    insecure = os.environ.get("OPNSENSE_INSECURE", "0") == "1"

    get_url = f"{uri}/api/unbound/settings/get"
    set_url = f"{uri}/api/unbound/settings/set"
    reconfigure_url = f"{uri}/api/unbound/service/reconfigure_general"

    current = request_json(get_url, api_key, api_secret, insecure)
    if enabled(get_stats(current)):
        print("Unbound reporting statistics are already enabled.")
        return

    response = request_json(
        set_url,
        api_key,
        api_secret,
        insecure,
        method="POST",
        payload={
            "unbound": {
                "general": {
                    "stats": "1",
                },
            },
        },
    )
    if response.get("result") != "saved":
        raise RuntimeError(f"Unbound reporting statistics update failed: {response}")

    reconfigure = request_json(
        reconfigure_url,
        api_key,
        api_secret,
        insecure,
        method="POST",
        payload={},
    )
    if reconfigure.get("status") != "ok":
        raise RuntimeError(f"Unbound general reconfigure failed: {reconfigure}")

    verified = request_json(get_url, api_key, api_secret, insecure)
    if not enabled(get_stats(verified)):
        raise RuntimeError("Unbound reporting statistics verification failed after update")

    print("Enabled Unbound reporting statistics.")


if __name__ == "__main__":
    try:
        main()
    except Exception as error:
        print(f"Error: {error}", file=sys.stderr)
        sys.exit(1)
