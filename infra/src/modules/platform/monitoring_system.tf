locals {
  # K3s shares metrics across components; keep the copies used by the dashboards.
  control_plane_service_monitors = {
    for component, patterns in {
      apiserver = [
        "(container|kubelet|scheduler)_.+",
        "apiserver_(request_body_size_bytes|response_sizes|watch_events_sizes)_.+",
        "apiserver_watch_(list_duration_seconds|cache_read_wait_seconds)_.+",
      ]
      kubelet = ["(apiserver|etcd|scheduler|workqueue|container)_.+"]
      } : component => {
      metricRelabelings = [{
        action       = "drop"
        sourceLabels = ["__name__"]
        regex        = join("|", patterns)
      }]
    }
  }
}

resource "kubernetes_manifest" "monitoring_system" {
  manifest = {
    apiVersion = "argoproj.io/v1alpha1"
    kind       = "Application"
    metadata = {
      name      = "monitoring-system"
      namespace = "argocd"
    }
    spec = {
      project = kubernetes_manifest.system_project.manifest.metadata.name
      sources = [{
        repoURL        = "ghcr.io/prometheus-community/charts"
        chart          = "kube-prometheus-stack"
        targetRevision = "93.1.1"
        helm = {
          releaseName = "monitoring-system"
          values = yamlencode({
            alertmanager = {
              alertmanagerSpec = {
                secrets = ["ntfy-auth"]
                # TODO: Revisit resource sizing after measuring usage.
                resources = { requests = { cpu = "10m", memory = "64Mi" } }
              }
              config = {
                receivers = [{
                  name = "ntfy"
                  webhook_configs = [{
                    url        = "http://ntfy.monitoring-system/alerts?template=alertmanager&click=${urlencode("https://grafana.${var.domain}/alerting/groups?alertmanager=Alertmanager")}"
                    max_alerts = 1
                    http_config = {
                      authorization = { credentials_file = "/etc/alertmanager/secrets/ntfy-auth/token" }
                    }
                  }]
                  }, {
                  name = "ntfy-watchdog"
                  webhook_configs = [{
                    url           = "http://ntfy.monitoring-system/"
                    send_resolved = false
                    http_config = {
                      authorization = { credentials_file = "/etc/alertmanager/secrets/ntfy-auth/token" }
                    }
                    payload = jsonencode({
                      topic       = "alerts"
                      title       = "Monitoring heartbeat missing"
                      message     = "Watchdog heartbeats stopped for ${var.domain}"
                      delay       = "15m"
                      sequence_id = "watchdog"
                    })
                  }]
                }]
                route = {
                  group_by        = ["namespace", "alertname", "instance"]
                  group_interval  = "5m"
                  group_wait      = "30s"
                  receiver        = "ntfy"
                  repeat_interval = "12h"
                  routes = [{
                    matchers        = ["alertname = Watchdog"]
                    receiver        = "ntfy-watchdog"
                    group_wait      = "0s"
                    group_interval  = "1m"
                    repeat_interval = "5m"
                  }]
                }
              }
            }
            grafana = {
              enabled                = false
              forceDeployDashboards  = true
              forceDeployDatasources = true
              additionalDataSources = [{
                name = "Loki"
                type = "loki"
                url  = "http://loki.loki:3100"
              }]
            }
            prometheusOperator = {
              # TODO: Revisit resource sizing after measuring usage.
              resources                = { requests = { cpu = "10m", memory = "64Mi" } }
              prometheusConfigReloader = { resources = { requests = { cpu = "10m", memory = "32Mi" } } }
              admissionWebhooks = {
                patch = { resources = { requests = { cpu = "10m", memory = "32Mi" } } }
              }
            }
            kube-state-metrics       = { resources = { requests = { cpu = "10m", memory = "32Mi" } } }
            prometheus-node-exporter = { resources = { requests = { cpu = "10m", memory = "32Mi" } } }
            # K3s embeds these components instead of running standalone pods.
            kubeControllerManager = { enabled = false }
            kubeScheduler         = { enabled = false }
            kubeProxy             = { enabled = false }
            kubeEtcd = {
              service        = { enabled = false }
              serviceMonitor = { enabled = false }
            }
            kubeApiServer = { serviceMonitor = local.control_plane_service_monitors.apiserver }
            kubelet       = { serviceMonitor = local.control_plane_service_monitors.kubelet }
            prometheus = {
              additionalPodMonitors = [{
                name              = "ztunnel"
                namespaceSelector = { matchNames = ["istio-system"] }
                selector          = { matchLabels = { app = "ztunnel" } }
                podTargetLabels   = ["app"]
                podMetricsEndpoints = [{
                  port = "ztunnel-stats"
                  path = "/stats/prometheus"
                }]
              }]
              additionalServiceMonitors = [{
                name              = "istiod"
                namespaceSelector = { matchNames = ["istio-system"] }
                selector          = { matchLabels = { app = "istiod" } }
                endpoints         = [{ port = "http-monitoring" }]
              }]
              prometheusSpec = {
                # Argo CD excludes static Endpoints.
                additionalScrapeConfigs = [{
                  job_name       = "kube-etcd"
                  static_configs = [{ targets = formatlist("%s:2381", var.control_plane_ips) }]
                }]
                ruleSelectorNilUsesHelmValues           = false
                serviceMonitorSelectorNilUsesHelmValues = false
                resources = {
                  limits   = { memory = "1Gi" }
                  requests = { cpu = "100m", memory = "512Mi" }
                }
                scrapeInterval = "60s"
                containers = [{
                  name = "prometheus"
                  env  = [{ name = "GOMEMLIMIT", value = "768MiB" }]
                }]
                retention = "6h"
                storageSpec = {
                  volumeClaimTemplate = {
                    spec = {
                      accessModes = ["ReadWriteOnce"]
                      resources = {
                        requests = {
                          storage = "2Gi"
                        }
                      }
                    }
                  }
                }
                podMonitorSelectorNilUsesHelmValues = false
                probeSelectorNilUsesHelmValues      = false
              }
            }
          })
        }
      }]
      destination       = { name = "in-cluster", namespace = "monitoring-system" }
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
}
