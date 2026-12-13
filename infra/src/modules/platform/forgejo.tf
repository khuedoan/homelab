resource "kubernetes_manifest" "forgejo" {
  manifest = {
    apiVersion = "argoproj.io/v1alpha1"
    kind       = "Application"
    metadata = {
      name      = "forgejo"
      namespace = "argocd"
    }
    spec = {
      project = kubernetes_manifest.system_project.manifest.metadata.name
      sources = [{
        repoURL        = "code.forgejo.org/forgejo-helm"
        chart          = "forgejo"
        targetRevision = "17.3.2"
        helm = {
          releaseName = "forgejo"
          values = yamlencode({
            fullnameOverride = "forgejo"
            image            = { tag = "16.0.6" }
            # TODO: Revisit resource sizing after measuring usage.
            resources = { requests = { cpu = "50m", memory = "128Mi" } }
            gitea = {
              admin = { existingSecret = "forgejo-admin" }
              oauth = [{
                name            = "SSO"
                provider        = "openidConnect"
                existingSecret  = "forgejo-sso"
                autoDiscoverUrl = "https://auth.${var.domain}/oauth2/openid/forgejo/.well-known/openid-configuration"
                scopes          = "openid,profile,email,groups"
                groupClaimName  = "groups"
                adminGroup      = "admins@${var.domain}"
                groupTeamMap = jsonencode({
                  "developers@${var.domain}" = { ops = ["developers"] }
                })
                groupTeamMapRemoval = true
              }]
              config = {
                database = { DB_TYPE = "sqlite3" }
                service = {
                  ENABLE_INTERNAL_SIGNIN           = false
                  ALLOW_ONLY_EXTERNAL_REGISTRATION = true
                }
                oauth2_client = {
                  ENABLE_AUTO_REGISTRATION = true
                  USERNAME                 = "preferred_username"
                }
                repository = {
                  ENABLE_PUSH_CREATE_ORG = true
                  DEFAULT_BRANCH         = "master"
                  DISABLED_REPO_UNITS    = "repo.wiki,repo.projects,repo.packages"
                  DISABLE_STARS          = true
                }
                "service.explore" = { DISABLE_USERS_PAGE = true }
                server = {
                  DOMAIN       = "git.${var.domain}"
                  ROOT_URL     = "https://git.${var.domain}"
                  LANDING_PAGE = "explore"
                  OFFLINE_MODE = true
                }
                webhook = { ALLOWED_HOST_LIST = "private" }
              }
            }
            persistence = {
              claimName = "forgejo-data"
              size      = "2Gi"
            }
            httpRoute = {
              enabled = true
              parentRefs = [{
                name        = "gateway"
                namespace   = "istio-system"
                sectionName = "https"
              }]
              hostnames = ["git.${var.domain}"]
            }
          })
        }
      }]
      destination       = { name = "in-cluster", namespace = "forgejo" }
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

resource "kubernetes_manifest" "forgejo_resources" {
  depends_on = [kubernetes_manifest.openbao]
  manifest = {
    apiVersion = "argoproj.io/v1alpha1"
    kind       = "Application"
    metadata = {
      name        = "forgejo-resources"
      namespace   = "argocd"
      annotations = { "argocd.argoproj.io/compare-options" = "IncludeMutationWebhook=true" }
    }
    spec = {
      project = kubernetes_manifest.system_project.manifest.metadata.name
      sources = [{
        repoURL        = "ghcr.io/bjw-s-labs/helm"
        chart          = "app-template"
        targetRevision = "5.3.0"
        helm = {
          releaseName = "forgejo-resources"
          values = yamlencode({
            global = { createDefaultServiceAccount = false }
            secrets = {
              admin = {
                forceRename = "forgejo-admin"

                annotations = { "argocd.argoproj.io/sync-wave" = "-1" }
                stringData = {
                  username = "forgejo_admin"
                  password = "bao:secret/data/forgejo/admin#password"
                }
              }
              sso = {
                forceRename = "forgejo-sso"
                stringData = {
                  key    = "forgejo"
                  secret = "bao:secret/data/forgejo/sso#client_secret"
                }
              }
            }
          })
        }
      }]
      destination       = { name = "in-cluster", namespace = "forgejo" }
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
