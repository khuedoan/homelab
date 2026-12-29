terraform {
  required_version = ">= 1.17.0"

  required_providers {
    opnsense = {
      source  = "browningluke/opnsense"
      version = "0.28.0"
    }
  }
}

provider "opnsense" {
  uri        = var.opnsense_uri
  api_key    = var.opnsense_api_key
  api_secret = var.opnsense_api_secret
}
