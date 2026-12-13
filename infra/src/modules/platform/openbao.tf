resource "kubernetes_manifest" "openbao" {
  depends_on = [kubernetes_manifest.cert_manager]
  manifest = {
    apiVersion = "argoproj.io/v1alpha1"
    kind       = "Application"
    metadata = {
      name      = "openbao"
      namespace = "argocd"
    }
    spec = {
      project = kubernetes_manifest.system_project.manifest.metadata.name
      sources = [{
        repoURL        = "ghcr.io/bank-vaults/helm-charts"
        chart          = "vault-operator"
        targetRevision = "1.24.1"
        helm = {
          releaseName = "openbao"
          values      = yamlencode({ watchNamespace = "openbao" })
        }
        }, {
        repoURL        = "ghcr.io/bank-vaults/helm-charts"
        chart          = "secrets-webhook"
        targetRevision = "0.4.1"
        helm = {
          releaseName = "openbao"
          values = yamlencode({
            certificate = { generate = false, useCertManager = true }
            autoscaling = { hpa = { enabled = false } }
            resources   = { requests = { cpu = "10m", memory = "32Mi" } }
            env = {
              PROVIDER                     = "bao"
              BAO_ROLE                     = "apps"
              BAO_SERVICEACCOUNT           = "default"
              BAO_ADDR                     = "http://openbao.openbao.svc.cluster.local:8200"
              BAO_PATH                     = "kubernetes"
              BAO_ADDR_ALLOWLIST           = "http://openbao.openbao.svc.cluster.local:8200"
              BAO_ALLOW_OBJECT_SKIP_VERIFY = "false"
            }
            secretsFailurePolicy = "Fail"
          })
        }
      }]
      destination       = { name = "in-cluster", namespace = "openbao" }
      ignoreDifferences = local.ignore_differences
      syncPolicy = merge(local.sync_policy, {
        automated = {
          enabled  = true
          prune    = true
          selfHeal = true
        }
      })
    }
  }
  lifecycle {
    prevent_destroy = true
  }
  wait {
    fields = {
      "status.sync.status"   = "Synced"
      "status.health.status" = "Healthy"
    }
  }
  timeouts {
    create = "15m"
    update = "15m"
  }
}

resource "kubernetes_manifest" "openbao_resources" {
  depends_on = [kubernetes_manifest.openbao]
  manifest = {
    apiVersion = "argoproj.io/v1alpha1"
    kind       = "Application"
    metadata = {
      name      = "openbao-resources"
      namespace = "argocd"
    }
    spec = {
      project = kubernetes_manifest.system_project.manifest.metadata.name
      sources = [{
        repoURL        = "ghcr.io/bjw-s-labs/helm"
        chart          = "app-template"
        targetRevision = "5.3.0"
        helm = {
          releaseName = "openbao-resources"
          values = yamlencode({
            global         = { createDefaultServiceAccount = false }
            serviceAccount = { main = { forceRename = "openbao" } }
            rbac = {
              roles = {
                main = {
                  forceRename = "openbao"
                  type        = "Role"
                  rules = [
                    {
                      apiGroups = [""]
                      resources = ["secrets"]
                      verbs     = ["get", "create", "update", "patch"]
                    },
                    {
                      apiGroups = [""]
                      resources = ["pods"]
                      verbs     = ["get", "update", "patch"]
                    },
                  ]
                }
              }
              bindings = {
                main = {
                  forceRename = "openbao"
                  type        = "RoleBinding"
                  roleRef = {
                    apiGroup = "rbac.authorization.k8s.io"
                    kind     = "Role"
                    name     = "openbao"
                  }
                  subjects = [
                    {
                      kind      = "ServiceAccount"
                      name      = "openbao"
                      namespace = "openbao"
                    },
                  ]
                }
                auth-delegator = {
                  forceRename = "openbao-auth-delegator"
                  type        = "ClusterRoleBinding"
                  roleRef = {
                    apiGroup = "rbac.authorization.k8s.io"
                    kind     = "ClusterRole"
                    name     = "system:auth-delegator"
                  }
                  subjects = [
                    {
                      kind      = "ServiceAccount"
                      name      = "openbao"
                      namespace = "openbao"
                    },
                  ]
                }
              }
            }
            persistence = {
              data = {
                forceRename = "openbao-data"
                type        = "persistentVolumeClaim"
                accessMode  = "ReadWriteOnce"
                size        = "2Gi"
                # TODO: Add tested backups for secrets storage.
                annotations = {
                  "argocd.argoproj.io/sync-wave"    = "1"
                  "argocd.argoproj.io/sync-options" = "Delete=false,Prune=false"
                }
              }
            }
            rawResources = {
              vault = {
                forceRename = "openbao"
                manifest = {
                  apiVersion = "vault.banzaicloud.com/v1alpha1"
                  kind       = "Vault"
                  metadata = {
                    namespace   = "openbao"
                    annotations = { "argocd.argoproj.io/sync-wave" = "1" }
                  }
                  spec = {
                    size            = 1
                    image           = "quay.io/openbao/openbao:2.7.1"
                    bankVaultsImage = "ghcr.io/bank-vaults/bank-vaults:v1.33.2"
                    configPath      = "/openbao/config"
                    serviceAccount  = "openbao"
                    statsdDisabled  = true
                    unsealConfig = {
                      kubernetes = {
                        secretNamespace = "openbao"
                        secretName      = "openbao-unseal"
                      }
                    }
                    config = {
                      api_addr      = "http://openbao.openbao.svc.cluster.local:8200"
                      cluster_addr  = "https://openbao.openbao.svc.cluster.local:8201"
                      disable_mlock = true
                      # TODO: Use verified TLS for in-cluster clients.
                      listener = { tcp = { address = "[::]:8200", tls_disable = true } }
                      storage  = { raft = { path = "/openbao/data" } }
                      ui       = true
                    }
                    volumeMounts = [{ name = "data", mountPath = "/openbao/data" }]
                    volumes = [
                      {
                        name                  = "data"
                        persistentVolumeClaim = { claimName = "openbao-data" }
                      },
                    ]
                    externalConfig = {
                      auth = [{
                        type   = "kubernetes"
                        path   = "kubernetes"
                        config = { kubernetes_host = "https://kubernetes.default.svc.cluster.local:443" }
                        roles = [{
                          name                             = "apps"
                          bound_service_account_names      = ["default"]
                          bound_service_account_namespaces = ["*"]
                          audience                         = "https://kubernetes.default.svc"
                          policies                         = ["apps"]
                          ttl                              = "5m"
                        }]
                      }]
                      policies = [{
                        name  = "apps"
                        rules = <<-EOT
                          path "secret/data/{{ "{{" }}identity.entity.aliases.$${ accessor `kubernetes` }.metadata.service_account_namespace{{ "}}" }}/*" {
                            capabilities = ["read"]
                          }
                        EOT
                      }]
                      secrets = [{
                        path    = "secret"
                        type    = "kv"
                        options = { version = "2" }
                        configuration = {
                          data = [for record, data in {
                            "forgejo/admin"   = { password = "$${randAlphaNum 32}" }
                            "immich/database" = { password = "$${randAlphaNum 32}" }
                            "kiali/session"   = { signing_key = "$${randAlphaNum 32}" }
                            "test/e2e"        = { value = "homelab-secret-injection" }
                            "wireguard/web" = {
                              session_secret = "$${randAlphaNum 32}"
                              csrf_secret    = "$${randAlphaNum 32}"
                            }
                            "monitoring-system/ntfy" = {
                              password_hash = "$${bcrypt (randAlphaNum 32)}"
                              token         = "tk_$${randAlphaNum 29}"
                            }
                            "zot/admin" = { password = "$${randAlphaNum 32}" }
                            } : {
                            name        = record
                            create_only = true
                            options     = { cas = 0 }
                            data        = data
                          }]
                        }
                      }]
                    }
                  }
                }
              }
              route = {
                forceRename = "openbao"
                manifest = {
                  apiVersion = "gateway.networking.k8s.io/v1"
                  kind       = "HTTPRoute"
                  metadata = {
                    namespace   = "openbao"
                    annotations = { "argocd.argoproj.io/sync-wave" = "2" }
                  }
                  spec = {
                    parentRefs = [
                      {
                        name        = "gateway"
                        namespace   = "istio-system"
                        sectionName = "https"
                      },
                    ]
                    hostnames = ["openbao.${var.domain}"]
                    rules     = [{ backendRefs = [{ name = "openbao", port = 8200 }] }]
                  }
                }
              }
            }
          })
        }
      }]
      destination       = { name = "in-cluster", namespace = "openbao" }
      ignoreDifferences = local.ignore_differences
      syncPolicy = merge(local.sync_policy, {
        automated = {
          enabled  = !var.recovery_mode
          prune    = true
          selfHeal = true
        }
      })
    }
  }
  lifecycle {
    prevent_destroy = true
  }
}
