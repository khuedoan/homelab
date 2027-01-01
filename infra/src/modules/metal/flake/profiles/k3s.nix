{
  config,
  lib,
  pkgs,
  hostConfig,
  k3s,
  ...
}:

{
  boot = {
    # TODO revisit THP after HA testing
    kernelParams = [ "transparent_hugepage=never" ];

    # k3s requires these to route traffic between pods and services.
    kernelModules = [ "br_netfilter" ];
    kernel.sysctl = {
      "net.ipv4.ip_forward" = 1;
      "net.bridge.bridge-nf-call-iptables" = 1;
    };
  };

  networking.firewall = {
    # https://docs.k3s.io/installation/requirements#inbound-rules-for-k3s-nodes
    allowedTCPPorts = [
      10250 # kubelet
      80 # HTTP ingress
      443 # HTTPS ingress
    ]
    ++ lib.optionals k3s.isServer [
      6443 # Kubernetes API server
      2379 # etcd client
      2380 # etcd peer
    ];
    allowedUDPPorts = [
      8472 # flannel VXLAN
    ];
    # Metrics are reachable only from cluster pods and nodes.
    extraCommands = lib.concatMapStringsSep "\n" (
      source:
      "iptables -A nixos-fw -s ${source} -p tcp -m multiport --dports 9100,2381,10257,10259 -j nixos-fw-accept"
    ) ([ "10.42.0.0/16" ] ++ k3s.nodeIPs);
  };

  systemd.services.k3s = {
    unitConfig = lib.mkIf (!k3s.clusterInit) {
      ConditionPathExists = config.services.k3s.tokenFile;
      RequiresMountsFor = "/var/lib/rancher/k3s";
    };
    # Prioritize etcd because heavy Ceph I/O can cause API server outages.
    # TODO buy separate disks for Ceph data.
    serviceConfig = lib.mkIf k3s.isServer {
      IOSchedulingClass = "best-effort";
      IOSchedulingPriority = 0;
    };
  };

  services.k3s = {
    enable = true;
    role = hostConfig.role;
    manifests = lib.mkIf k3s.isServer {
      gateway-api.source = pkgs.fetchurl {
        url = "https://github.com/kubernetes-sigs/gateway-api/releases/download/v1.4.0/standard-install.yaml";
        hash = "sha256-akAp5mFEbWSt2GagDs3EDBQhm2h3erYUxc2qwK20gfE=";
      };
    };
    clusterInit = k3s.clusterInit;
    serverAddr = lib.mkIf (!k3s.clusterInit) "https://${k3s.vip}:6443";
    tokenFile = lib.mkIf (!k3s.clusterInit) (
      if k3s.isServer then
        "/var/lib/rancher/k3s/server/token"
      else
        "/var/lib/rancher/k3s/server/agent-token"
    );
    disable = lib.optionals k3s.isServer [
      "traefik" # Use Istio for Gateway API
      "servicelb" # Use kube-vip for LoadBalancer services
      "local-storage" # use Rook Ceph for storage
    ];
    extraFlags = [
      "--node-ip=${hostConfig.ip}"
    ]
    ++ lib.optionals k3s.isServer [
      "--secrets-encryption"
      "--etcd-expose-metrics"
      "--kube-controller-manager-arg=bind-address=0.0.0.0"
      "--kube-scheduler-arg=bind-address=0.0.0.0"
      "--tls-san=${k3s.vip}"
      "--cluster-cidr=10.42.0.0/16"
      "--service-cidr=10.43.0.0/16"
    ];
  };
}
