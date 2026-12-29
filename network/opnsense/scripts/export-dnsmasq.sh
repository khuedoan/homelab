#!/usr/bin/env bash

set -euo pipefail

: "${OPNSENSE_URI:?Set OPNSENSE_URI to the OPNsense base URI}"
: "${OPNSENSE_API_KEY:?Set OPNSENSE_API_KEY to the OPNsense API key}"
: "${OPNSENSE_API_SECRET:?Set OPNSENSE_API_SECRET to the OPNsense API secret}"

output_dir="${1:-network/opnsense/exports}"
base_uri="${OPNSENSE_URI%/}"
config_file="$(mktemp)"
trap 'rm -f "$config_file"' EXIT

chmod 600 "$config_file"
printf 'user = "%s:%s"\n' "$OPNSENSE_API_KEY" "$OPNSENSE_API_SECRET" > "$config_file"
if [[ "${OPNSENSE_INSECURE:-0}" == "1" ]]; then
  printf 'insecure = true\n' >> "$config_file"
fi

mkdir -p "$output_dir"

curl_args=(
  --config "$config_file"
  --fail-with-body
  --silent
  --show-error
)

curl "${curl_args[@]}" \
  "$base_uri/api/dnsmasq/settings/get" \
  > "$output_dir/dnsmasq-settings.json"

search() {
  local endpoint="$1"
  local output="$2"

  curl "${curl_args[@]}" \
    --request POST \
    --header "Content-Type: application/json" \
    --data-binary '{"current":1,"rowCount":9999,"sort":{},"searchPhrase":""}' \
    "$base_uri/api/dnsmasq/settings/$endpoint" \
    > "$output_dir/$output"
}

search search_range dnsmasq-ranges.json
search search_host dnsmasq-hosts.json
search search_option dnsmasq-options.json
search search_boot dnsmasq-boots.json

printf 'Exported read-only Dnsmasq data to %s\n' "$output_dir"
