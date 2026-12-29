# OPNsense configuration backup

This directory contains a full OPNsense XML configuration backup for disaster
recovery. It is not an ongoing declarative configuration system.

The latest plaintext backup is:

```text
backups/config-OPNsense.derpinginprod.com-20261229155847.xml
```

The `.gitignore` file prevents `.xml` files from being committed. Before
committing the backup, encrypt it with age and commit only the `.xml.age`
file. Never commit the plaintext XML.

## Record the source system

Before using a backup for recovery, record these details in this README or in
the commit message:

- Exact installed OPNsense release.
- Hardware model and NIC names.
- WAN interface and WAN address assignment.
- LAN interface, address, subnet, and VLANs.
- DHCP ranges and static reservations.
- DNS resolver or forwarding configuration.
- Firewall aliases and rules.
- NAT and port-forward rules.
- VPN configuration.
- Certificate names and issuers.
- Any settings that must be changed after restore.

The XML `<firmware version="1.0.1"><version>v9</version>` marker is
configuration-schema metadata and is not sufficient to identify the exact
installed OPNsense release.

## Create the age recipient

Generate an age key outside the repository:

```sh
mkdir -p ~/.config/age
age-keygen -o ~/.config/age/opnsense-key.txt
```

The command prints the public recipient. Replace the placeholder in
`recipient.txt` with that public recipient. Keep the private key outside the
repository and back it up securely.

## Encrypt the backup

```sh
age -r "$(cat network/opnsense/recipient.txt)" \
  -o network/opnsense/backups/config-OPNsense.derpinginprod.com-20261229155847.xml.age \
  network/opnsense/backups/config-OPNsense.derpinginprod.com-20261229155847.xml
```

The `.xml.age` file is safe to commit. The plaintext `.xml` remains ignored.

After the encrypted file has been verified, delete the plaintext XML from the
working tree:

```sh
rm network/opnsense/backups/config-OPNsense.derpinginprod.com-20261229155847.xml
```

Do not delete the plaintext file until the encrypted backup has been verified.

## Restore manually

1. Install the exact OPNsense release recorded with the backup.
2. Complete the initial OPNsense setup enough to reach the web interface.
3. Decrypt the backup to a temporary file:

   ```sh
   age -d \
     -i ~/.config/age/opnsense-key.txt \
     -o /tmp/opnsense-config.xml \
     network/opnsense/backups/config-OPNsense.derpinginprod.com-20261229155847.xml.age
   ```

4. In OPNsense, open **System > Configuration > Backups**.
5. Restore `/tmp/opnsense-config.xml`.
6. Reboot when OPNsense requests it.
7. Verify WAN access, LAN access, VLAN routing, DHCP, DNS, firewall rules,
   NAT, VPNs, certificates, and local service DNS.
8. Change any hardware-specific, WAN-specific, credential-specific, or
   certificate-specific settings required by the replacement appliance.
9. Delete the temporary plaintext file:

   ```sh
   rm /tmp/opnsense-config.xml
   ```

## Cluster dependencies

The restored router must preserve the network assumptions in
`metal/inventories/prod.yml`:

- Control-plane endpoint: `192.168.1.100`
- Metal nodes: `192.168.1.110` through `192.168.1.113`
- Kubernetes load-balancer pool: `192.168.1.224/27`

The node addresses should be DHCP reservations or static assignments. The
load-balancer pool must be reachable from the LAN or from any VLAN that needs
to access cluster services.

## Export current Dnsmasq data

Before migrating from Dnsmasq DHCP to Kea, export the current Dnsmasq ranges,
host/static mappings, custom options, boot entries, and global settings:

```sh
export OPNSENSE_URI="https://opnsense.example.com"
export OPNSENSE_API_KEY="..."
export OPNSENSE_API_SECRET="..."
export OPNSENSE_INSECURE=0

network/opnsense/scripts/export-dnsmasq.sh
```

Set `OPNSENSE_INSECURE=1` only when the OPNsense certificate is self-signed and
you have verified that the URI is correct.

The script writes read-only API responses to `network/opnsense/exports/`.
The JSON exports are ignored by Git. API credentials are read from environment
variables and are never written to the export files.

## Terraform API automation

`terraform/` uses the pinned `browningluke/opnsense` provider version `0.28.0`.
It is an explicit, opt-in layer for selected API-managed resources. The full
XML backup remains the complete disaster-recovery snapshot.

The configuration currently manages:

- The singleton Unbound settings resource.
- A plain DNS forward for all queries to `9.9.9.9`.
- One DNSBL policy using HaGeZi Multi NORMAL, OISD, and StevenBlack.
- Registration of DHCP static mappings into Unbound.
- A Kea DHCPv4 LAN subnet with:
  - Subnet `192.168.1.0/24`.
  - Pool `192.168.1.100-192.168.1.245`.
  - Gateway `192.168.1.1`.
  - DNS server `192.168.1.1`.
  - One-day valid lifetime.
  - Domain `derpinginprod.com`.
- Kea static reservations for `DoorBell`, `sprinkler`, and `homeass`.
- Dnsmasq singleton import with `enabled=false`.

The singleton Unbound settings resource is imported with the fixed ID
`unbound_settings`. Running `terraform plan` will import it into state and
show the changes required to match the Terraform configuration.

Create API credentials in OPNsense under **System > Access > Users > API
keys**. Use a dedicated user with only the permissions required by the resources
you later manage.

Copy `terraform.tfvars.example` to `terraform.tfvars` and replace the
placeholders, or supply the values through environment variables:

```sh
export TF_VAR_opnsense_uri="https://opnsense.example.com"
export TF_VAR_opnsense_api_key="..."
export TF_VAR_opnsense_api_secret="..."
```

Initialize and inspect the provider:

```sh
terraform -chdir=network/opnsense/terraform init
terraform -chdir=network/opnsense/terraform plan
```

Before applying, inspect the plan carefully. If OPNsense already has a DNSBL
policy with the selected lists, Terraform may propose creating a duplicate.
In that case, import the existing policy UUID instead of applying a duplicate.

The `register_dhcp_static_mappings` setting registers Kea static reservations
into Unbound. It does not register dynamic DHCP leases. Each important client
must have a Kea static reservation with a hostname. The system domain under
**System > Settings > General** must also be the domain that should be used for
the registered names.

## Kea DHCP migration

The provider version `0.28.0` does not expose a Terraform resource for the
global Kea DHCPv4 service enable/disable setting. Terraform calls
`scripts/enable-kea-dhcpv4.py` to check the current state and attempt the API
update. The script sends the exact GUI form payload captured from
`Services > Kea DHCP > DHCPv4`, including the full general/lease/HA form fields
and `interfaces: "lan"` string. It enforces the desired global state:

- Enabled.
- LAN only.
- Global valid lifetime `86400` seconds by default.
- Manual configuration disabled.
- Socket retries/wait empty.
- Decline probation empty.
- Firewall rules enabled.
- Raw DHCP socket.
- No compatibility flags.
- Lease expiration fields empty.
- HA disabled.
- HA server name empty.
- HA max unacked clients `2`.

The global valid lifetime is configurable with
`kea_global_valid_lifetime`; it defaults to `86400`, matching the Terraform
subnet's one-day valid lifetime.

On OPNsense 26.7.11p3, this exact payload successfully enabled Kea on LAN.
If `/api/kea/dhcpv4/set` still returns HTTP 500, the script exits with manual
UI instructions. Enable Kea manually under **Services > Kea DHCP > DHCPv4**:
check **Enabled**, select **LAN**, and apply.

Terraform calls `scripts/enable-kea-dhcpv4.py` through a `terraform_data`
local-exec provisioner. The script:

- Reads the current `/api/kea/dhcpv4/get` settings.
- Checks every global Kea DHCPv4 setting that the Terraform provider does not
  manage.
- Reverts manual changes to those global settings to the desired values.
- Builds the exact GUI form payload from the desired global state.
- Attempts to enable Kea DHCPv4 on LAN only when needed.
- If `/api/kea/dhcpv4/set` returns HTTP 500, exits with manual UI instructions.
- Reconfigures Kea.
- Reads the settings again and verifies the result.

The script reads credentials from `OPNSENSE_URI`, `OPNSENSE_API_KEY`, and
`OPNSENSE_API_SECRET`. Set `OPNSENSE_INSECURE=1` only for a verified
self-signed certificate. The script never prints the API key or secret.

The `terraform_data` trigger is a timestamp, so the script runs on every
Terraform apply. It is an imperative check and does not provide Terraform
drift state for the global Kea settings. The exact GUI payload is the supported
API path on OPNsense 26.7.11p3; manual UI enablement is a fallback if it gets
HTTP 500.

The provider version `0.28.0` also does not expose the Unbound statistics
toggle used by the Reporting page. Terraform calls
`scripts/enable-unbound-reporting.py` through a `terraform_data` local-exec
provisioner. The script:

- Reads `/api/unbound/settings/get`.
- Checks `unbound.general.stats`.
- Sets `stats = "1"` through `/api/unbound/settings/set` when needed.
- Reconfigures general Unbound settings.
- Reads the settings again and verifies the result.

The script reads credentials from `OPNSENSE_URI`, `OPNSENSE_API_KEY`, and
`OPNSENSE_API_SECRET`. Set `OPNSENSE_INSECURE=1` only for a verified
self-signed certificate.

The manual fallback is:

```text
Reporting > Unbound DNS > Settings > Enabled
```

Check **EnableUnbound statistics**, then click **Apply**.

Run the Terraform target with:

```sh
terraform -chdir=network/opnsense/terraform apply \
  -target=terraform_data.enable_unbound_reporting
```

The `terraform_data` trigger is a timestamp, so the script runs on every
Terraform apply. It is an imperative check and does not provide Terraform
drift state for the Reporting setting.

The current provider schema has no `enable_statistics` attribute. A future
published provider release containing that attribute could manage this setting
with:

```hcl
general = {
  enable_statistics = true
}
```

Do not upgrade to the provider's unreleased main branch solely for this
setting. Test a published provider release separately before changing the
pinned version.

Migration sequence:

1. Create a full XML backup.
2. Run `terraform plan`.
3. Apply only the Kea subnet and reservations:

   ```sh
   terraform -chdir=network/opnsense/terraform apply \
     -target=opnsense_kea_dhcpv4_subnet.lan \
     -target=opnsense_kea_dhcpv4_reservation.static
   ```

4. During a maintenance window, disable Dnsmasq DNS & DHCP in OPNsense. This
   is a deliberate service switch; do not leave both DHCP servers active on
   the same LAN.
5. Apply the Terraform data target that calls the Kea enablement script:

   ```sh
   terraform -chdir=network/opnsense/terraform apply \
     -target=terraform_data.enable_kea_dhcpv4
   ```

6. Verify Kea leases, gateway option 3, DNS option 6, and static reservations.
7. Apply the Dnsmasq singleton change to set `enabled=false`:

   ```sh
   terraform -chdir=network/opnsense/terraform apply \
     -target=opnsense_dnsmasq_settings.settings
   ```

8. Renew DHCP leases on representative clients.
9. Verify public DNS reaches Quad9 through Unbound and blocked domains return
   NXDOMAIN.
10. Verify `DoorBell`, `sprinkler`, and `homeass` resolve to their static
    reservation addresses.

The Kea subnet resource advertises only `192.168.1.1` as DHCP option 6. This
forces clients to use OPNsense/Unbound as their DNS server. The same address is
advertised as DHCP option 3, the default gateway.

Apply mode is separate and explicit:

```sh
terraform -chdir=network/opnsense/terraform apply
```

The provider is pre-v1 and is explicitly not production-recommended by its
maintainer. Pin its version, test upgrades separately, and start with low-risk
resources such as DNS host overrides or DHCP reservations. Firewall rules,
interfaces, VLANs, routes, gateways, and NAT are higher-risk and should be
tested on a disposable appliance first.

Terraform state may contain API responses and resource configuration. Do not
commit `terraform.tfstate`, `terraform.tfstate.backup`, or `*.tfvars`. Use
protected local state or a remote state backend with encryption and access
control.

## Security

The full XML can contain:

- Password hashes.
- API keys.
- Authorized keys.
- Key pairs or other key material.
- Pre-shared keys.
- VPN secrets.
- Certificates and private keys.
- Dynamic DNS credentials.

Treat the plaintext XML as a secret. Do not paste it into issues, chat, logs,
or command output. Keep the age private key outside the repository and back it
up separately.
