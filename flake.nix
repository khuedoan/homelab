{
  inputs = {
    nixpkgs.url = "github:nixos/nixpkgs/nixos-26.05";
    nixpkgs-unstable.url = "github:nixos/nixpkgs/nixos-unstable";
    nixie.url = "github:khuedoan/nixie/master";
  };

  outputs =
    {
      nixpkgs,
      nixpkgs-unstable,
      nixie,
      ...
    }:
    let
      system = "x86_64-linux";

      pkgs = nixpkgs.legacyPackages.${system};
      inherit (nixpkgs-unstable.legacyPackages.${system}) just mdbook mdbook-mermaid;
    in
    {
      formatter.${system} = pkgs.nixfmt-tree;

      devShells.${system}.default = pkgs.mkShell {
        packages = with pkgs; [
          nixie.packages.${system}.default
          just
          (python3.withPackages (ps: with ps; [
            cloudflare
            hvac
            kanidm
            pyyaml
            requests
          ]))
          go
          golangci-lint
          jq
          kanidm_1_11
          kubectl
          kubernetes-helm
          mdbook
          mdbook-mermaid
          nixfmt-tree
          ruff
          openssh
          opentofu
          pass
          terragrunt
          velero
        ];
      };
    };
}
