include "root" {
  path = find_in_parent_folders("root.hcl")
}

dependencies {
  paths = ["../metal"]
}

inputs = {
  hosts      = jsondecode(file("${get_terragrunt_dir()}/../metal/hosts.json"))
  vip        = jsondecode(file("${get_terragrunt_dir()}/config.json")).vip
  kubeconfig = "${get_terragrunt_dir()}/../kubeconfig.yaml"
}
