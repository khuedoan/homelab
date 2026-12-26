variable "hosts" {
  type        = any
  description = "Host inventory keyed by host name"

  validation {
    condition = alltrue([
      for host in var.hosts : try(contains(["server", "agent"], host.role), false)
    ])
    error_message = "Each host must declare a K3s role of server or agent."
  }

  validation {
    condition = alltrue([
      for host in var.hosts : try(host.init, false) == false || try(host.init == true && host.role == "server", false)
    ])
    error_message = "The optional init flag must be a boolean and only servers may set it to true."
  }

  validation {
    condition     = length([for host in var.hosts : host if try(host.init, false) == true]) == 1
    error_message = "Exactly one server must have init set to true."
  }

  validation {
    condition     = length([for host in var.hosts : host if try(host.role, "") == "server"]) % 2 == 1
    error_message = "The number of K3s servers must be odd."
  }
}

variable "cluster" {
  type = object({
    vip                = string
    load_balancer_cidr = string
    network = object({
      prefix_length = number
      gateway       = string
    })
  })
  description = "Cluster network settings"
}
