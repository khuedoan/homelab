include "root" {
  path = find_in_parent_folders("root.hcl")
}

dependencies {
  paths = ["../argocd"]
}

dependency "cluster" {
  config_path = "../cluster"
}

dependency "backup" {
  config_path = "../backup"
}

locals {
  cluster = jsondecode(file("${get_terragrunt_dir()}/../cluster/config.json"))
  hosts   = jsondecode(file("${get_terragrunt_dir()}/../metal/hosts.json"))
}

inputs = {
  kubeconfig         = dependency.cluster.outputs.kubeconfig_path
  load_balancer_cidr = local.cluster.load_balancer_cidr
  control_plane_ips  = [for host in local.hosts : host.ip if host.role == "server"]
  domain             = "staging.khuedoan.com"
  backup             = dependency.backup.outputs.backup

  # Staging is single node
  ceph_replica_count = 1
}
