{
  description = "Pinned upstream Headscale and Tailscale with hybrid-handshake integration tests";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/9de57ddbd4f8f6001f08020a2db0187e2e499888";
    headscale.url = "github:juanfont/headscale/ce6e445748f3e56aba55f3c7bf72ade140fb83e4";
    headscale.inputs.nixpkgs.follows = "nixpkgs";
    tailscale.url = "github:tailscale/tailscale/667f2ffce42829c5b385973e6198bfb382328a1d";
    tailscale.inputs.nixpkgs.follows = "nixpkgs";
  };

  outputs =
    {
      self,
      nixpkgs,
      headscale,
      tailscale,
    }:
    let
      systems = [
        "x86_64-linux"
        "aarch64-linux"
        "aarch64-darwin"
      ];
      eachSystem = nixpkgs.lib.genAttrs systems;
    in
    {
      packages = eachSystem (system: {
        headscale = headscale.packages.${system}.headscale;
        tailscale = tailscale.packages.${system}.tailscale;
        default = self.packages.${system}.headscale;
      });

      nixosModules = {
        headscale = headscale.nixosModules.headscale;
        tailscale = { lib, pkgs, ... }: {
          services.tailscale.package =
            lib.mkDefault
              self.packages.${pkgs.stdenv.hostPlatform.system}.tailscale;
        };
        default = {
          imports = [
            self.nixosModules.headscale
            self.nixosModules.tailscale
          ];
        };
      };

      checks = eachSystem (
        system:
        {
          inherit (self.packages.${system}) headscale tailscale;
        }
        // nixpkgs.lib.optionalAttrs (system == "x86_64-linux") {
          hybrid-direct = nixpkgs.legacyPackages.${system}.testers.runNixOSTest (
            import ./tests/hybrid.nix {
              inherit self headscale;
              relay = false;
            }
          );
          hybrid-derp = nixpkgs.legacyPackages.${system}.testers.runNixOSTest (
            import ./tests/hybrid.nix {
              inherit self headscale;
              relay = true;
            }
          );
        }
      );

      formatter = eachSystem (system: nixpkgs.legacyPackages.${system}.nixfmt);
    };
}
