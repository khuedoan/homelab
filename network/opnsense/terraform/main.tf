import {
  to = opnsense_unbound_settings.settings
  id = "unbound_settings"
}

resource "opnsense_unbound_settings" "settings" {
  general = {
    enabled                       = true
    port                          = 53
    register_dhcp_leases          = true
    register_dhcp_static_mappings = true
    local_zone_type               = "transparent"
    enable_reload_cache_flush     = true
    listen_interfaces             = ["lan"]
  }

  forwarding = {
    enabled = true
  }

  acls = {
    default_action = "allow"
  }

  advanced = {
    hide_identity = true
    hide_version  = true

    logging = {
      verbosity_level = 1
    }
  }
}

resource "opnsense_unbound_forward" "quad9_all_queries" {
  enabled     = true
  type        = "query"
  domain      = ""
  server_ip   = var.quad9_server
  server_port = 53
  verify_cn   = ""
}

resource "opnsense_unbound_dnsbl" "all_clients" {
  enabled     = true
  type        = var.dnsbl_types
  description = var.dnsbl_description
  nxdomain    = true
}

resource "opnsense_kea_dhcpv4_subnet" "lan" {
  subnet         = "192.168.1.0/24"
  description    = "LAN"
  auto_collect   = false
  pools          = ["192.168.1.100-192.168.1.245"]
  routers        = ["192.168.1.1"]
  dns_servers    = ["192.168.1.1"]
  domain_name    = "derpinginprod.com"
  valid_lifetime = 86400
}

resource "opnsense_kea_dhcpv4_reservation" "static" {
  for_each = var.kea_static_reservations

  subnet_id   = opnsense_kea_dhcpv4_subnet.lan.id
  ip_address  = each.value.ip_address
  mac_address = each.value.mac_address
  hostname    = each.value.hostname
  description = each.value.description
}

import {
  to = opnsense_dnsmasq_settings.settings
  id = "dnsmasq_settings"
}

resource "opnsense_dnsmasq_settings" "settings" {
  enabled = false
}

resource "terraform_data" "enable_kea_dhcpv4" {
  triggers_replace = [timestamp()]

  provisioner "local-exec" {
    command = "OPNSENSE_KEA_VALID_LIFETIME=${var.kea_global_valid_lifetime} python3 ../scripts/enable-kea-dhcpv4.py"
  }
}

resource "terraform_data" "enable_unbound_reporting" {
  triggers_replace = [timestamp()]

  provisioner "local-exec" {
    command = "python3 ../scripts/enable-unbound-reporting.py"
  }
}
