variable "opnsense_uri" {
  description = "OPNsense base URI, for example https://opnsense.example.com"
  type        = string
  default     = null
}

variable "opnsense_api_key" {
  description = "OPNsense API key"
  type        = string
  default     = null
  sensitive   = true
}

variable "opnsense_api_secret" {
  description = "OPNsense API secret"
  type        = string
  default     = null
  sensitive   = true
}

variable "quad9_server" {
  description = "Quad9 DNS server used for plain DNS forwarding"
  type        = string
  default     = "9.9.9.9"
}

variable "dnsbl_types" {
  description = "OPNsense built-in DNS blocklist identifiers"
  type        = set(string)
  default     = ["hgz002", "oisd0", "sb"]
}

variable "dnsbl_description" {
  description = "Description for the Terraform-managed DNSBL policy"
  type        = string
  default     = "Terraform managed HaGeZi Multi NORMAL, OISD, and StevenBlack"
}

variable "kea_static_reservations" {
  description = "Kea DHCPv4 static reservations"
  type = map(object({
    ip_address  = string
    mac_address = string
    hostname    = string
    description = string
  }))
  default = {
    DoorBell = {
      ip_address  = "192.168.1.20"
      mac_address = "14:ea:63:39:15:8d"
      hostname    = "DoorBell"
      description = "DoorBell"
    }
    sprinkler = {
      ip_address  = "192.168.1.63"
      mac_address = "b8:27:eb:a6:23:ed"
      hostname    = "sprinkler"
      description = "sprinkler"
    }
    homeass = {
      ip_address  = "192.168.1.33"
      mac_address = "6c:2b:59:e9:fe:a7"
      hostname    = "homeass"
      description = "Home Assistant"
    }
  }
}

variable "kea_global_valid_lifetime" {
  description = "Global Kea DHCPv4 valid lifetime in seconds"
  type        = number
  default     = 86400
}
