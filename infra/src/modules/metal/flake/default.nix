{
  nixpkgs,
  disko,
  nixie,
  hosts,
  cluster,
}:

{
  installer = nixpkgs.lib.nixosSystem {
    system = "x86_64-linux";
    modules = [
      nixie.nixosModules.nixie-agent
      ./profiles/installer.nix
    ];
  };
}
// nixpkgs.lib.mapAttrs (
  name: hostConfig:
  let
    isServer = hostConfig.role == "server";
  in
  nixpkgs.lib.nixosSystem {
    system = "x86_64-linux";
    specialArgs = {
      inherit hostConfig;
      network = cluster.network;
      k3s = {
        inherit isServer;
        clusterInit = hostConfig.init or false;
        vip = cluster.vip;
        loadBalancerCIDR = cluster.load_balancer_cidr;
        nodeIPs = nixpkgs.lib.mapAttrsToList (_: host: host.ip) hosts;
      };
    };
    modules = [
      disko.nixosModules.disko
      ./configuration.nix
      ./profiles/network.nix
      ./profiles/k3s.nix
      ./profiles/rook-ceph.nix
      {
        networking.hostName = name;
      }
    ]
    ++ nixpkgs.lib.optional isServer ./profiles/kube-vip.nix;
  }
) hosts
