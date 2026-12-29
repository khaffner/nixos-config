{
  description = "NixOS configuration for Kevin's machines";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-26.11";

    home-manager = {
      url = "github:nix-community/home-manager/release-26.11";
      inputs.nixpkgs.follows = "nixpkgs";
    };
  };

  outputs = { nixpkgs, home-manager, ... }:
    let
      mkHost = configuration: nixpkgs.lib.nixosSystem {
        modules = [
          configuration
          home-manager.nixosModules.home-manager
        ];
      };
    in
    {
      nixosConfigurations = {
        GPDMICROPC2 = mkHost ./configuration-GPDMICROPC2.nix;
        T490 = mkHost ./configuration-T490.nix;
        T570 = mkHost ./configuration-T570.nix;
      };
    };
}
